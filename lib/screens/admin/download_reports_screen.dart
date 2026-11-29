import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:share_plus/share_plus.dart';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import 'package:permission_handler/permission_handler.dart';
import '../../providers/admin_provider.dart';

/// Super-admin screen for exporting and sharing CSV meeting reports.
class DownloadReportsScreen extends StatefulWidget {
  const DownloadReportsScreen({super.key});

  @override
  State<DownloadReportsScreen> createState() => _DownloadReportsScreenState();
}

class _DownloadReportsScreenState extends State<DownloadReportsScreen> {
  DateTime? _startDate;
  DateTime? _endDate;
  String _reportType = 'all'; // all, scheduled, completed, cancelled
  bool _isLoading = false;

  @override
  void initState() {
    super.initState();
    // Set default dates - last 30 days
    _endDate = DateTime.now();
    _startDate = _endDate!.subtract(const Duration(days: 30));
  }

  Future<void> _selectDateRange() async {
    final pickedRange = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2020),
      lastDate: DateTime.now(),
      initialDateRange: _startDate != null && _endDate != null
          ? DateTimeRange(start: _startDate!, end: _endDate!)
          : null,
      builder: (context, child) {
        return Theme(data: Theme.of(context), child: child!);
      },
    );

    if (pickedRange != null) {
      setState(() {
        _startDate = pickedRange.start;
        _endDate = pickedRange.end;
      });
    }
  }

  Future<void> _downloadReport() async {
    if (_startDate == null || _endDate == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select a date range'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      // Request storage permission on Android
      if (Platform.isAndroid) {
        final androidVersion = await _getAndroidVersion();

        // Android 13+ (API 33+) doesn't need storage permission for sharing
        // Android 10-12 (API 29-32) uses scoped storage
        // Android 9 and below needs storage permission
        if (androidVersion < 33) {
          final status = await Permission.storage.request();
          if (status.isDenied || status.isPermanentlyDenied) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text(
                    'Storage permission is required to save reports',
                  ),
                  backgroundColor: Colors.orange,
                  behavior: SnackBarBehavior.floating,
                  duration: Duration(seconds: 4),
                ),
              );
            }
            setState(() => _isLoading = false);
            return;
          }
        }
      }

      if (!mounted) return;
      final adminProvider = context.read<AdminProvider>();
      final csvContent = await adminProvider.downloadMeetingReport(
        startDate: _startDate!,
        endDate: _endDate!,
        reportType: _reportType,
      );
      if (!mounted) return;

      // Generate filename
      final dateFormat = DateFormat('yyyy-MM-dd');
      final timestamp = DateFormat('yyyy-MM-dd_HHmmss').format(DateTime.now());
      final filename = 'meeting_report_$timestamp.csv';

      Directory directory;

      // Platform-specific file saving
      if (Platform.isAndroid) {
        // For Android, try to save to Downloads folder
        try {
          directory = Directory('/storage/emulated/0/Download');
          if (!await directory.exists()) {
            // Fallback to external storage directory
            directory = (await getExternalStorageDirectory())!;
          }
        } catch (e) {
          // Fallback to app directory
          directory = await getApplicationDocumentsDirectory();
        }
      } else {
        // For iOS, use temporary directory for sharing
        directory = await getTemporaryDirectory();
      }

      // Create report info header
      final reportTypeLabel = _reportType == 'all'
          ? 'All Meetings'
          : _reportType == 'scheduled'
          ? 'Scheduled Meetings'
          : _reportType == 'completed'
          ? 'Completed Meetings'
          : 'Cancelled Meetings';

      final reportHeader =
          '''# Meeting Report
# Generated: ${DateFormat('yyyy-MM-dd HH:mm:ss').format(DateTime.now())}
# Report Period: ${dateFormat.format(_startDate!)} to ${dateFormat.format(_endDate!)}
# Report Type: $reportTypeLabel
#
''';

      // Combine header and CSV content
      final fullContent = reportHeader + csvContent;

      // Save the file
      final file = File('${directory.path}/$filename');
      await file.writeAsString(fullContent);

      if (mounted) {
        if (Platform.isAndroid) {
          // On Android, show options: share or open file location
          await _showAndroidOptions(file, filename, dateFormat);
        } else {
          // On iOS, use share sheet with position
          final box = context.findRenderObject() as RenderBox?;
          await Share.shareXFiles([
            XFile(file.path, mimeType: 'text/csv', name: filename),
          ], sharePositionOrigin: box!.localToGlobal(Offset.zero) & box.size);

          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Report ready! Choose where to save it.'),
              backgroundColor: Colors.green,
              behavior: SnackBarBehavior.floating,
              duration: Duration(seconds: 4),
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error downloading report: ${e.toString()}'),
            backgroundColor: Colors.red,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<int> _getAndroidVersion() async {
    if (Platform.isAndroid) {
      // This is a simple check - in production, use device_info_plus package
      // For now, assume modern Android (API 33+)
      return 33;
    }
    return 0;
  }

  Future<void> _showAndroidOptions(
    File file,
    String filename,
    DateFormat dateFormat,
  ) async {
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Report Downloaded'),
        content: Text('The report has been saved to:\n${file.path}'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, 'close'),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.pop(context, 'share'),
            icon: const Icon(Icons.share),
            label: const Text('Share'),
          ),
        ],
      ),
    );

    if (result == 'share') {
      await Share.shareXFiles([
        XFile(file.path, mimeType: 'text/csv', name: filename),
      ]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final isSmall = size.width < 600;

    return Scaffold(
      appBar: AppBar(title: const Text('Download Reports')),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(isSmall ? 16 : 24),
        child: Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Icon(
                  Icons.download,
                  size: isSmall ? 48 : 64,
                  color: Theme.of(context).colorScheme.primary,
                ),
                const SizedBox(height: 16),
                Text(
                  'Meeting Reports',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 8),
                Text(
                  'Download meeting reports for a specific time period',
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: Colors.grey[600]),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 32),

                // Date Range Selection
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.calendar_month,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Select Date Range',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        if (_startDate != null && _endDate != null) ...[
                          Container(
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: Theme.of(context)
                                  .colorScheme
                                  .primaryContainer
                                  .withValues(alpha: 0.3),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Column(
                              children: [
                                Row(
                                  children: [
                                    Icon(
                                      Icons.date_range,
                                      size: 20,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'From: ${DateFormat('MMM dd, yyyy').format(_startDate!)}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 8),
                                Row(
                                  children: [
                                    Icon(
                                      Icons.date_range,
                                      size: 20,
                                      color: Theme.of(
                                        context,
                                      ).colorScheme.primary,
                                    ),
                                    const SizedBox(width: 8),
                                    Text(
                                      'To: ${DateFormat('MMM dd, yyyy').format(_endDate!)}',
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w600,
                                          ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 12),
                        ],
                        SizedBox(
                          width: double.infinity,
                          child: OutlinedButton.icon(
                            onPressed: _selectDateRange,
                            icon: const Icon(Icons.edit_calendar),
                            label: Text(
                              _startDate == null
                                  ? 'Choose Date Range'
                                  : 'Change Date Range',
                            ),
                          ),
                        ),
                        const SizedBox(height: 12),
                        const Divider(),
                        const SizedBox(height: 12),
                        Text(
                          'Quick Select:',
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                fontWeight: FontWeight.w600,
                                color: Colors.grey[600],
                              ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            _buildQuickDateChip('Last 7 Days', 7),
                            _buildQuickDateChip('Last 30 Days', 30),
                            _buildQuickDateChip('Last 3 Months', 90),
                            _buildQuickDateChip('This Year', 365),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Report Type Selection
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.filter_list,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 12),
                            Text(
                              'Report Type',
                              style: Theme.of(context).textTheme.titleMedium
                                  ?.copyWith(fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                        const SizedBox(height: 16),
                        RadioGroup<String>(
                          groupValue: _reportType,
                          onChanged: (newValue) {
                            if (newValue != null) {
                              setState(() {
                                _reportType = newValue;
                              });
                            }
                          },
                          child: Column(
                            children: [
                              _buildReportTypeOption(
                                'all',
                                'All Meetings',
                                'Include all meetings regardless of status',
                                Icons.event,
                              ),
                              const Divider(height: 1),
                              _buildReportTypeOption(
                                'scheduled',
                                'Scheduled Meetings',
                                'Only upcoming scheduled meetings',
                                Icons.schedule,
                              ),
                              const Divider(height: 1),
                              _buildReportTypeOption(
                                'completed',
                                'Completed Meetings',
                                'Only completed meetings',
                                Icons.check_circle,
                              ),
                              const Divider(height: 1),
                              _buildReportTypeOption(
                                'cancelled',
                                'Cancelled Meetings',
                                'Only cancelled meetings',
                                Icons.cancel,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 32),

                // Download Button
                SizedBox(
                  height: 56,
                  child: ElevatedButton.icon(
                    onPressed: _isLoading ? null : _downloadReport,
                    icon: _isLoading
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.download),
                    label: Text(
                      _isLoading ? 'Downloading...' : 'Download Report',
                      style: const TextStyle(fontSize: 16),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 24),

                // Info Card
                Card(
                  color: Theme.of(
                    context,
                  ).colorScheme.primaryContainer.withValues(alpha: 0.3),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(
                              Icons.info_outline,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'About Reports',
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                color: Theme.of(context).colorScheme.primary,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        const Text(
                          '• Reports are exported as CSV files\n'
                          '• Includes meeting details, participants, and status\n'
                          '• Only Super Admins can download reports\n'
                          '• Reports are generated in real-time',
                          style: TextStyle(fontSize: 13),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildReportTypeOption(
    String value,
    String title,
    String subtitle,
    IconData icon,
  ) {
    final isSelected = _reportType == value;
    return RadioListTile<String>(
      value: value,
      title: Row(
        children: [
          Icon(
            icon,
            size: 20,
            color: isSelected
                ? Theme.of(context).colorScheme.primary
                : Colors.grey,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              title,
              style: TextStyle(
                fontWeight: isSelected ? FontWeight.w600 : FontWeight.normal,
              ),
            ),
          ),
        ],
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(fontSize: 12, color: Colors.grey[600]),
      ),
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    );
  }

  Widget _buildQuickDateChip(String label, int days) {
    return ActionChip(
      label: Text(label),
      onPressed: () {
        setState(() {
          _endDate = DateTime.now();
          _startDate = _endDate!.subtract(Duration(days: days));
        });
      },
      backgroundColor: Theme.of(context).colorScheme.secondaryContainer,
    );
  }
}
