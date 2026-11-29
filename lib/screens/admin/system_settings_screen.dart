import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../providers/auth_provider.dart';
import '../../providers/admin_provider.dart';

/// Super-admin configuration screen for organization policies, allowed domains, and blocked emails.
class SystemSettingsScreen extends StatefulWidget {
  const SystemSettingsScreen({super.key});

  @override
  State<SystemSettingsScreen> createState() => _SystemSettingsScreenState();
}

class _SystemSettingsScreenState extends State<SystemSettingsScreen> {
  final _formKey = GlobalKey<FormState>();
  late TextEditingController _orgNameController;
  late TextEditingController _newDomainController;
  late TextEditingController _maxDurationController;
  late TextEditingController _advanceBookingController;
  late TextEditingController _startTimeController;
  late TextEditingController _endTimeController;

  final List<String> _tempAllowedDomains = [];
  bool _requireApproval = false;
  bool _allowRecurring = true;
  bool _isEditing = false;

  @override
  void initState() {
    super.initState();
    final settings = context.read<AdminProvider>().systemSettings;
    _orgNameController = TextEditingController(text: settings.organizationName);
    _newDomainController = TextEditingController();
    _tempAllowedDomains.addAll(settings.allowedDomains);
    _maxDurationController = TextEditingController(
      text: settings.maxMeetingDuration.toString(),
    );
    _advanceBookingController = TextEditingController(
      text: settings.advanceBookingDays.toString(),
    );
    _startTimeController = TextEditingController(
      text: settings.workingHours['start'] ?? '08:00',
    );
    _endTimeController = TextEditingController(
      text: settings.workingHours['end'] ?? '20:00',
    );
    _requireApproval = settings.requireApproval;
    _allowRecurring = settings.allowRecurringMeetings;
  }

  @override
  void dispose() {
    _orgNameController.dispose();
    _newDomainController.dispose();
    _maxDurationController.dispose();
    _advanceBookingController.dispose();
    _startTimeController.dispose();
    _endTimeController.dispose();
    super.dispose();
  }

  Future<void> _saveSettings() async {
    if (!_formKey.currentState!.validate()) return;

    final adminProvider = context.read<AdminProvider>();
    final authProvider = context.read<AuthProvider>();
    final currentUser = authProvider.appUser;

    if (currentUser == null) return;

    try {
      await adminProvider.updateSystemSettings(
        organizationName: _orgNameController.text.trim(),
        allowedDomains: _tempAllowedDomains,
        requireApproval: _requireApproval,
        maxMeetingDuration: int.parse(_maxDurationController.text.trim()),
        advanceBookingDays: int.parse(_advanceBookingController.text.trim()),
        allowRecurringMeetings: _allowRecurring,
        workingHours: {
          'start': _startTimeController.text.trim(),
          'end': _endTimeController.text.trim(),
        },
      );

      if (mounted) {
        setState(() => _isEditing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Settings saved successfully'),
            backgroundColor: Colors.green,
            duration: Duration(seconds: 4),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(adminProvider.error ?? 'Failed to save settings'),
            backgroundColor: Colors.red,
            duration: const Duration(seconds: 4),
          ),
        );
      }
    }
  }

  void _addDomain() {
    final domain = _newDomainController.text.trim();
    if (domain.isEmpty) return;

    // Basic domain validation
    final domainRegex = RegExp(
      r'^[a-zA-Z0-9][a-zA-Z0-9-]{0,61}[a-zA-Z0-9]?\.[a-zA-Z]{2,}$',
    );

    if (!domainRegex.hasMatch(domain)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Invalid domain format (e.g., example.com)'),
          backgroundColor: Colors.red,
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }

    if (_tempAllowedDomains.contains(domain)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Domain already added'),
          backgroundColor: Colors.orange,
          duration: Duration(seconds: 4),
        ),
      );
      return;
    }

    setState(() {
      _tempAllowedDomains.add(domain);
      _newDomainController.clear();
    });
  }

  void _removeDomain(String domain) {
    setState(() {
      _tempAllowedDomains.remove(domain);
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('System Settings'),
        actions: [
          if (_isEditing)
            TextButton.icon(
              onPressed: () {
                setState(() {
                  _isEditing = false;
                  // Reset values
                  final settings = context.read<AdminProvider>().systemSettings;
                  _orgNameController.text = settings.organizationName;
                  _tempAllowedDomains.clear();
                  _tempAllowedDomains.addAll(settings.allowedDomains);
                  _maxDurationController.text = settings.maxMeetingDuration
                      .toString();
                  _advanceBookingController.text = settings.advanceBookingDays
                      .toString();
                  _requireApproval = settings.requireApproval;
                  _allowRecurring = settings.allowRecurringMeetings;
                });
              },
              icon: const Icon(Icons.close),
              label: const Text('Cancel'),
            )
          else
            IconButton(
              icon: const Icon(Icons.edit),
              onPressed: () => setState(() => _isEditing = true),
              tooltip: 'Edit Settings',
            ),
        ],
      ),
      body: Consumer<AdminProvider>(
        builder: (context, adminProvider, _) {
          return SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: Form(
              key: _formKey,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Warning Banner
                  if (_isEditing)
                    Container(
                      padding: const EdgeInsets.all(12),
                      margin: const EdgeInsets.only(bottom: 16),
                      decoration: BoxDecoration(
                        color: Colors.orange.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: Colors.orange.withValues(alpha: 0.3),
                        ),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.warning, color: Colors.orange),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              'Changes to system settings will affect all users. Be careful!',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ),
                        ],
                      ),
                    ),

                  // Organization Settings
                  _buildSectionTitle('Organization'),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _orgNameController,
                            enabled: _isEditing,
                            decoration: const InputDecoration(
                              labelText: 'Organization Name',
                              prefixIcon: Icon(Icons.business),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Please enter organization name';
                              }
                              return null;
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Domain Management
                  _buildSectionTitle('Allowed Email Domains'),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Only users with email addresses from these domains can sign in',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: Colors.grey[600]),
                          ),
                          const SizedBox(height: 16),

                          // Empty state or domain list
                          if (_tempAllowedDomains.isEmpty)
                            Container(
                              padding: const EdgeInsets.all(16),
                              decoration: BoxDecoration(
                                color: Colors.orange.withValues(alpha: 0.1),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: Colors.orange.withValues(alpha: 0.3),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber,
                                    color: Colors.orange[800],
                                    size: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      'No domains configured. Only existing users can login!',
                                      style: TextStyle(
                                        color: Colors.orange[800],
                                        fontSize: 13,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            )
                          else
                            ...List.generate(_tempAllowedDomains.length, (
                              index,
                            ) {
                              final domain = _tempAllowedDomains[index];
                              return Container(
                                margin: const EdgeInsets.only(bottom: 8),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 8,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.green.withValues(alpha: 0.1),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(
                                    color: Colors.green.withValues(alpha: 0.3),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.check_circle,
                                      color: Colors.green,
                                      size: 20,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        '@$domain',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.w500,
                                        ),
                                      ),
                                    ),
                                    if (_isEditing)
                                      IconButton(
                                        icon: const Icon(
                                          Icons.delete_outline,
                                          color: Colors.red,
                                        ),
                                        onPressed: () => _removeDomain(domain),
                                        tooltip: 'Remove domain',
                                      ),
                                  ],
                                ),
                              );
                            }),

                          // Add new domain (only in edit mode)
                          if (_isEditing) ...[
                            const SizedBox(height: 16),
                            const Divider(),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Expanded(
                                  child: TextField(
                                    controller: _newDomainController,
                                    decoration: const InputDecoration(
                                      labelText: 'Add Domain',
                                      hintText: 'example.com',
                                      prefixIcon: Icon(
                                        Icons.add_circle_outline,
                                      ),
                                      helperText:
                                          'Enter domain without @ symbol',
                                    ),
                                    onSubmitted: (_) => _addDomain(),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ElevatedButton.icon(
                                  onPressed: _addDomain,
                                  icon: const Icon(Icons.add),
                                  label: const Text('Add'),
                                  style: ElevatedButton.styleFrom(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 24,
                                      vertical: 16,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Meeting Settings
                  _buildSectionTitle('Meeting Settings'),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        children: [
                          TextFormField(
                            controller: _maxDurationController,
                            enabled: _isEditing,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Max Meeting Duration (minutes)',
                              prefixIcon: Icon(Icons.timer),
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Please enter max duration';
                              }
                              final num = int.tryParse(value);
                              if (num == null || num < 15 || num > 480) {
                                return 'Duration must be between 15 and 480 minutes';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          TextFormField(
                            controller: _advanceBookingController,
                            enabled: _isEditing,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(
                              labelText: 'Advance Booking Days',
                              prefixIcon: Icon(Icons.calendar_today),
                              helperText:
                                  'How far in advance can meetings be booked',
                            ),
                            validator: (value) {
                              if (value == null || value.isEmpty) {
                                return 'Please enter advance booking days';
                              }
                              final num = int.tryParse(value);
                              if (num == null || num < 1 || num > 365) {
                                return 'Must be between 1 and 365 days';
                              }
                              return null;
                            },
                          ),
                          const SizedBox(height: 16),
                          SwitchListTile(
                            title: const Text('Require Approval'),
                            subtitle: const Text(
                              'New users need admin approval',
                            ),
                            value: _requireApproval,
                            onChanged: _isEditing
                                ? (value) =>
                                      setState(() => _requireApproval = value)
                                : null,
                          ),
                          SwitchListTile(
                            title: const Text('Allow Recurring Meetings'),
                            subtitle: const Text(
                              'Users can create recurring meetings',
                            ),
                            value: _allowRecurring,
                            onChanged: _isEditing
                                ? (value) =>
                                      setState(() => _allowRecurring = value)
                                : null,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Working Hours
                  _buildSectionTitle('Working Hours'),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextFormField(
                              controller: _startTimeController,
                              enabled: _isEditing,
                              decoration: const InputDecoration(
                                labelText: 'Start Time',
                                prefixIcon: Icon(Icons.access_time),
                                hintText: '08:00',
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),
                          const Text('to'),
                          const SizedBox(width: 16),
                          Expanded(
                            child: TextFormField(
                              controller: _endTimeController,
                              enabled: _isEditing,
                              decoration: const InputDecoration(
                                labelText: 'End Time',
                                prefixIcon: Icon(Icons.access_time),
                                hintText: '20:00',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 24),

                  // Blocked Emails
                  _buildSectionTitle('Blocked Emails'),
                  const SizedBox(height: 12),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (adminProvider
                              .systemSettings
                              .blockedEmails
                              .isEmpty)
                            const Padding(
                              padding: EdgeInsets.all(16),
                              child: Center(child: Text('No blocked emails')),
                            )
                          else
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: adminProvider
                                  .systemSettings
                                  .blockedEmails
                                  .map(
                                    (email) => Chip(
                                      label: Text(email),
                                      deleteIcon: _isEditing
                                          ? const Icon(Icons.close, size: 18)
                                          : null,
                                      onDeleted: _isEditing
                                          ? () async {
                                              final user = context
                                                  .read<AuthProvider>()
                                                  .appUser;
                                              if (user != null) {
                                                await adminProvider
                                                    .unblockUserEmail(email);
                                              }
                                            }
                                          : null,
                                      backgroundColor: Colors.red.withValues(
                                        alpha: 0.15,
                                      ),
                                    ),
                                  )
                                  .toList(),
                            ),
                          if (_isEditing) ...[
                            const SizedBox(height: 16),
                            OutlinedButton.icon(
                              onPressed: () =>
                                  _showBlockEmailDialog(adminProvider),
                              icon: const Icon(Icons.add),
                              label: const Text('Block Email'),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 32),

                  // Save Button
                  if (_isEditing)
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton.icon(
                        onPressed: _saveSettings,
                        icon: const Icon(Icons.save),
                        label: const Text('Save Settings'),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.all(16),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildSectionTitle(String title) {
    return Text(
      title,
      style: Theme.of(
        context,
      ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
    );
  }

  void _showBlockEmailDialog(AdminProvider adminProvider) {
    final emailController = TextEditingController();

    showDialog(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Block Email'),
        content: TextField(
          controller: emailController,
          decoration: const InputDecoration(
            labelText: 'Email Address',
            hintText: 'user@example.com',
          ),
          keyboardType: TextInputType.emailAddress,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () async {
              final email = emailController.text.trim();
              if (email.isEmpty || !email.contains('@')) {
                return;
              }
              Navigator.pop(dialogContext);
              final user = context.read<AuthProvider>().appUser;
              if (user != null) {
                await adminProvider.blockUserEmail(email, user.uid, user.email);
              }
            },
            child: const Text('Block'),
          ),
        ],
      ),
    );
  }
}
