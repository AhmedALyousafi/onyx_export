import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:onyx_upload/core/style/app_colors.dart';
import 'package:onyx_upload/features/upload_screen/presentation/controller/upload_screen_cubit.dart';
import 'package:onyx_upload/features/upload_screen/presentation/controller/upload_screen_state.dart';

class ColumnSelectorDialog extends StatelessWidget {
  const ColumnSelectorDialog({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<FileUploadCubit, FileUploadState>(
      builder: (context, state) {
        if (state.headers.isEmpty) {
          return const Center(child: Text('No columns available'));
        }

        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Select Columns to Display',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 300,
              width: 300,
              child: ListView.builder(
                itemCount: state.headers.length,
                itemBuilder: (context, index) {
                  final header = state.headers[index];
                  final isSelected = state.selectedColumns.contains(header);
                  return CheckboxListTile(
                    title: Text(header),
                    value: isSelected,
                    onChanged: (_) {
                      context.read<FileUploadCubit>().toggleColumnSelection(header);
                    },
                    activeColor: kPrimaryColor,
                    controlAffinity: ListTileControlAffinity.leading,
                  );
                },
              ),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(
                  onPressed: () {
                    // Select all columns
                    context.read<FileUploadCubit>()
                      ..clearSelectedColumns()
                      ..toggleColumnSelection(''); // This will show all columns
                    Navigator.of(context).pop();
                  },
                  child: const Text('Show All'),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  onPressed: () => Navigator.of(context).pop(),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: kPrimaryColor,
                    foregroundColor: Colors.white,
                  ),
                  child: const Text('Done'),
                ),
              ],
            ),
          ],
        );
      },
    );
  }
}
