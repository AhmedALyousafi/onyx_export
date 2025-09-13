import 'dart:convert';
import 'dart:developer';
import 'dart:typed_data';

import 'package:bloc/bloc.dart';
import 'package:csv/csv.dart';
import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:pluto_grid/pluto_grid.dart';
import 'package:onyx_upload/core/extensions/widgets/models/drag_model.dart';
import 'package:onyx_upload/features/upload_screen/presentation/controller/upload_screen_state.dart';

class FileUploadCubit extends Cubit<FileUploadState> {
  FileUploadCubit() : super(FileUploadState());

  Map<int, String?> selectedDropdownPerRow = {};

  // ==================== معالجة الملفات ====================

  Future<void> pickAndProcessExcelFile() async {
    emit(state.copyWith(
      isLoading: true, 
      plutoColumns: [], 
      plutoRows: [], 
      hasDataError: false,
      errorMessage: null,
    ));
    
    try {
      FilePickerResult? result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['xlsx', 'csv'],
        allowMultiple: false,
      );

      if (result != null && result.files.isNotEmpty) {
        final file = result.files.first;
        final bytes = file.bytes;
        
        if (bytes != null) {
          if (file.extension == 'csv') {
            _processCSVFile(bytes);
          } else if (file.extension == 'xlsx' || file.extension == 'xls') {
            _processExcelFile(bytes);
          } else {
            emit(state.copyWith(
              isLoading: false,
              errorMessage: 'نوع الملف غير مدعوم',
              hasDataError: true,
            ));
          }
        } else {
          emit(state.copyWith(
            isLoading: false,
            errorMessage: 'الملف فارغ',
            hasDataError: true,
          ));
        }
      } else {
        emit(state.copyWith(isLoading: false));
      }
    } catch (e) {
      log("Error picking file: ${e.toString()}");
      emit(state.copyWith(
        isLoading: false, 
        errorMessage: "خطأ في اختيار الملف: ${e.toString()}",
        hasDataError: true,
      ));
    }
  }

  void _processCSVFile(Uint8List bytes) {
    try {
      String csvString = utf8.decode(bytes);
      List<List<dynamic>> fields = const CsvToListConverter().convert(csvString);
      
      // Find the maximum number of columns in any row
      int maxCols = 0;
      for (var row in fields) {
        if (row.length > maxCols) {
          maxCols = row.length;
        }
      }
      
      // Ensure all rows have the same number of columns
      List<List<dynamic>> processedFields = fields.map((row) {
        if (row.length < maxCols) {
          // Pad with empty strings if row is shorter than max columns
          return List<dynamic>.from(row)..addAll(
            List.filled(maxCols - row.length, '')
          );
        } else if (row.length > maxCols) {
          // Truncate if row is longer (shouldn't happen with CSV but just in case)
          return row.sublist(0, maxCols);
        }
        return row;
      }).toList();
      
      // Pass the current selected columns to maintain column selection
      _updateStateWithData(processedFields, selectedColumns: state.selectedColumns);
    } catch (e) {
      log("Error processing CSV: $e");
      emit(state.copyWith(
        errorMessage: 'فشل في معالجة ملف CSV',
        isLoading: false,
        hasDataError: true,
      ));
    }
  }

  void _processExcelFile(Uint8List bytes) {
    try {
      var excel = Excel.decodeBytes(bytes);
      if (excel.tables.isEmpty) {
        emit(state.copyWith(
          errorMessage: 'الملف لا يحتوي على أي جداول',
          isLoading: false,
          hasDataError: true,
        ));
        return;
      }

      String firstSheetName = excel.tables.keys.first;
      var sheet = excel.tables[firstSheetName];

      List<List<dynamic>> rows = [];
      if (sheet != null) {
        // Find the maximum number of columns in any row, including empty ones
        int maxCols = 0;
        
        // First pass: find the maximum column index used in the sheet
        for (var row in sheet.rows) {
          if (row.isNotEmpty) {
            // Get the last non-null cell's index in this row
            for (int i = row.length - 1; i >= 0; i--) {
              if (row[i]?.value != null) {
                if (i + 1 > maxCols) {
                  maxCols = i + 1; // +1 because we want 1-based column count
                }
                break;
              }
            }
          }
        }
        
        // If no data found, use the first row's length as reference
        if (maxCols == 0 && sheet.rows.isNotEmpty) {
          maxCols = sheet.rows.first.length;
        }

        // Process each row to ensure consistent number of columns
        for (var row in sheet.rows) {
          // Convert row to List<dynamic> and handle null values
          final rowData = List<dynamic>.generate(maxCols, (index) {
            // If this cell exists in the row, use its value (or empty string if null)
            // Otherwise use empty string for missing cells
            return index < row.length 
                ? (row[index]?.value?.toString().trim() ?? '') 
                : '';
          });
          
          // Add all rows, even if they're empty
          rows.add(rowData);
        }
        
        // If no rows were found, add an empty row with the correct number of columns
        if (rows.isEmpty && maxCols > 0) {
          rows.add(List.filled(maxCols, ''));
        }
      }

      // Pass the current selected columns to maintain column selection
      _updateStateWithData(rows, selectedColumns: state.selectedColumns);
    } catch (e) {
      log("Error processing Excel: $e");
      emit(state.copyWith(
        errorMessage: 'فشل في معالجة ملف Excel',
        isLoading: false,
        hasDataError: true,
      ));
    }
  }

  void _updateStateWithData(List<List<dynamic>> rows, {List<String>? selectedColumns}) {
    if (rows.isEmpty) {
      emit(state.copyWith(
        tableData: [],
        headers: [],
        showTable: false,
        isLoading: false,
        plutoColumns: [],
        plutoRows: [],
        hasDataError: true,
        errorMessage: 'الملف لا يحتوي على بيانات',
      ));
      return;
    }

    // Get headers from first row
    final allHeaders = rows.first.map((e) => e.toString()).toList();
    
    // Use selected columns if provided, otherwise use all columns
    final visibleHeaders = (selectedColumns?.isNotEmpty ?? false)
        ? allHeaders.where((h) => selectedColumns!.contains(h)).toList()
        : allHeaders;

    // Process all rows to ensure consistent column handling
    final processedRows = _processAllRows(rows, allHeaders.length);

    // Create Pluto Grid columns only for visible headers
    final newPlutoColumns = visibleHeaders.map((header) {
      return PlutoColumn(
        title: header,
        field: _toFieldName(header),
        type: PlutoColumnType.text(),
        enableSorting: true,
        enableEditingMode: false,
        width: header.length * 10.0 + 50,
        textAlign: PlutoColumnTextAlign.center,
      );
    }).toList();

    // Create Pluto Grid rows with only visible columns (skip header row)
    final List<PlutoRow> newPlutoRows = processedRows.length > 1 
      ? processedRows.sublist(1).map<PlutoRow>((rowData) {
          final cells = <String, PlutoCell>{};
          
          for (int i = 0; i < visibleHeaders.length; i++) {
            final header = visibleHeaders[i];
            final originalIndex = allHeaders.indexOf(header);
            final value = (originalIndex < rowData.length && rowData[originalIndex] != null)
                ? rowData[originalIndex].toString().trim()
                : '';
            cells[_toFieldName(header)] = PlutoCell(value: value);
          }
          
          return PlutoRow(cells: cells);
        }).toList()
      : [];

    emit(state.copyWith(
      tableData: processedRows,
      headers: allHeaders,
      showTable: true,
      isLoading: false,
      selectedColumns: [],
      plutoColumns: newPlutoColumns,
      plutoRows: newPlutoRows,
      hasDataError: false,
      errorMessage: null,
    ));
  }

  // Process all rows to ensure consistent column handling
  List<List<dynamic>> _processAllRows(List<List<dynamic>> rows, int expectedLength) {
    return rows.map((row) => _processRow(row, expectedLength)).toList();
  }

  // Process a single row to ensure it has the expected number of columns
  List<dynamic> _processRow(List<dynamic> row, int expectedLength) {
    // If row has exactly the expected length, return as is
    if (row.length == expectedLength) {
      return row.map((cell) => cell?.toString().trim() ?? '').toList();
    }
    
    // If row is shorter than expected, pad with empty strings
    if (row.length < expectedLength) {
      return List<dynamic>.from(row.map((cell) => cell?.toString().trim() ?? ''))
        ..addAll(List.filled(expectedLength - row.length, ''));
    }
    
    // If row is longer than expected, truncate to expected length
    return row.take(expectedLength)
        .map((cell) => cell?.toString().trim() ?? '')
        .toList();
  }

  String _toFieldName(String title) {
    return title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]+'), '_');
  }

  void ignoreHeaderErrors() {
    emit(state.copyWith(ignoreHeaderErrors: true, hasDataError: false));
  }

  void setSelectedTemplate(String templateName) {
    emit(state.copyWith(selectedTemplate: templateName));
  }

  void buildPlutoGridFromSelectedColumns(List<String> selectedColumns) {
    final newPlutoColumns = selectedColumns.map((columnName) {
      return PlutoColumn(
        title: columnName,
        field: _toFieldName(columnName),
        type: PlutoColumnType.text(),
        enableSorting: true,
        readOnly: true,
        width: columnName.length * 10.0 + 50,
      );
    }).toList();

    final List<PlutoRow> newPlutoRows = [];

    emit(state.copyWith(
      plutoColumns: newPlutoColumns,
      plutoRows: newPlutoRows,
      showTable: true,
      selectedColumns: selectedColumns,
      hasDataError: false,
    ));
  }

  // ==================== دوال إدارة الحالة ====================
  
  void updateSelectedHeaders(List<String> newHeaders) {
    emit(state.copyWith(headers: newHeaders));
  }
  
  void showBanner() {
    emit(state.copyWith(showMessage: !state.showMessage));
  }

  void textShow(String? val) {
    emit(state.copyWith(customTextFildTable: val));
  }

  void textTable(String? val) {
    emit(state.copyWith(customDropdownTable: val));
  }

  void showTable() {
    emit(state.copyWith(showTable: !state.showTable));
  }

  void checkbox() {
    emit(state.copyWith(checkbox: !state.checkbox));
  }

  void setSelectedDropdown(int rowIndex, String? value) {
    selectedDropdownPerRow[rowIndex] = value;
    emit(state.copyWith(customDropdownTable: value));
  }

  String? getSelectedDropdown(int rowIndex) {
    return selectedDropdownPerRow[rowIndex];
  }

  void setCustomHeaders(List<String> headers) {
    emit(state.copyWith(customHeaders: headers));
  }

  void toggleColumnSelection(String columnName) {
    final List<String> newSelectedColumns = List.from(state.selectedColumns);

    if (newSelectedColumns.contains(columnName)) {
      newSelectedColumns.remove(columnName);
    } else {
      newSelectedColumns.add(columnName);
    }

    // If no columns are selected, show all columns
    if (newSelectedColumns.isEmpty) {
      emit(state.copyWith(selectedColumns: []));
      if (state.tableData.isNotEmpty) {
        _updateStateWithData(state.tableData);
      }
    } else {
      // Update with selected columns
      emit(state.copyWith(selectedColumns: newSelectedColumns));
      if (state.tableData.isNotEmpty) {
        _updateStateWithData(state.tableData, selectedColumns: newSelectedColumns);
      }
    }
  }

  void clearSelectedColumns() {
    emit(state.copyWith(selectedColumns: []));
  }

  void moveItemToSelected(CustomDragTargetDetails item) {
    if (!state.selectedItems.any((selectedItem) => selectedItem.data == item.data)) {
      final newAvailable = List<CustomDragTargetDetails>.from(state.availableItems)..remove(item);
      final newSelected = List<CustomDragTargetDetails>.from(state.selectedItems)..add(item);
      emit(state.copyWith(
        availableItems: newAvailable, 
        selectedItems: newSelected
      ));
    }
  }

  // ==================== دوال الشبكة ====================

  List<String> generateMainTableHeaders() {
    return state.customHeaders.isNotEmpty ? state.customHeaders : state.headers;
  }

  bool cleanAndCheckEmptyCells(List<List<dynamic>> tableData) {
    if (tableData.isEmpty || tableData.length < 2) return false;

    final dataRow = tableData[1];
    for (final cell in dataRow) {
      if (cell == null || cell.toString().trim().isEmpty) {
        return true;
      }
    }
    return false;
  }

  bool getCellTextStyle() {
    if (state.tableData.isEmpty || state.tableData.length < 2) return true;

    var row = state.tableData[1];
    for (var cellValue in row) {
      if (cellValue.toString().trim().isEmpty) return true;
    }
    return false;
  }
}