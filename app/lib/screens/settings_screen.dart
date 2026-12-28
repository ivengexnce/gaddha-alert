import 'package:flutter/material.dart';

class SettingsScreen extends StatefulWidget {
  final bool isCarProfile;
  final ValueChanged<bool> onProfileChanged;
  final ThemeMode themeMode;
  final ValueChanged<ThemeMode> onThemeChanged;
  final String localeCode;
  final ValueChanged<String> onLocaleChanged;
  final String apiBaseUrl;
  final String? signedInEmail;
  final bool backgroundAlertsEnabled;
  final ValueChanged<bool> onToggleBackgroundAlerts;
  final Future<String?> Function(String email, String password) onSignIn;
  final VoidCallback onSignOut;
  final VoidCallback onDeleteData;

  const SettingsScreen({
    super.key,
    required this.isCarProfile,
    required this.onProfileChanged,
    required this.themeMode,
    required this.onThemeChanged,
    required this.localeCode,
    required this.onLocaleChanged,
    required this.apiBaseUrl,
    this.signedInEmail,
    required this.backgroundAlertsEnabled,
    required this.onToggleBackgroundAlerts,
    required this.onSignIn,
    required this.onSignOut,
    required this.onDeleteData,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  final _emailCtrl = TextEditingController();
  final _pwCtrl = TextEditingController();
  bool _signingIn = false;
  String? _authMsg;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _pwCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            'Settings',
            style: Theme.of(context)
                .textTheme
                .headlineSmall
                ?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 14),

          // In-app sign-in & automatic phone device provisioning
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: widget.signedInEmail != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Connected Account',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        Text('${widget.signedInEmail} · phone device provisioned'),
                        const SizedBox(height: 10),
                        OutlinedButton.icon(
                          onPressed: widget.onSignOut,
                          icon: const Icon(Icons.logout),
                          label: const Text('Sign Out'),
                        ),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const Text('Sign In to Sync Reports Online',
                            style: TextStyle(fontWeight: FontWeight.w700)),
                        const SizedBox(height: 4),
                        const Text(
                          'Auto-registers this phone so queued reports sync without CLI tokens.',
                          style: TextStyle(fontSize: 12),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _emailCtrl,
                          keyboardType: TextInputType.emailAddress,
                          decoration: const InputDecoration(
                            labelText: 'Email',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        TextField(
                          controller: _pwCtrl,
                          obscureText: true,
                          decoration: const InputDecoration(
                            labelText: 'Password',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        if (_authMsg != null) ...[
                          const SizedBox(height: 8),
                          Text(_authMsg!, style: const TextStyle(fontSize: 12, color: Colors.red)),
                        ],
                        const SizedBox(height: 10),
                        ElevatedButton.icon(
                          onPressed: _signingIn
                              ? null
                              : () async {
                                  setState(() {
                                    _signingIn = true;
                                    _authMsg = null;
                                  });
                                  final err = await widget.onSignIn(
                                    _emailCtrl.text,
                                    _pwCtrl.text,
                                  );
                                  if (mounted) {
                                    setState(() {
                                      _signingIn = false;
                                      _authMsg = err;
                                    });
                                  }
                                },
                          icon: _signingIn
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.login),
                          label: const Text('Sign In & Sync'),
                        ),
                      ],
                    ),
            ),
          ),
          const SizedBox(height: 14),

          Card(
            child: Column(
              children: [
                SwitchListTile(
                  title: const Text('Alerts Over Google Maps'),
                  subtitle: const Text(
                    'Keeps GPS foreground monitoring active for voice warnings even when Google Maps is open.',
                  ),
                  value: widget.backgroundAlertsEnabled,
                  onChanged: widget.onToggleBackgroundAlerts,
                ),
                const Divider(height: 1),
                SwitchListTile(
                  title: const Text('Car / Fleet Alert Profile'),
                  subtitle: const Text(
                    'On: fewer deduplicated alerts (30 s cooldown). Off: scooter helmet mode (12 s).',
                  ),
                  value: widget.isCarProfile,
                  onChanged: widget.onProfileChanged,
                ),
                const Divider(height: 1),
                ListTile(
                  title: const Text('Theme'),
                  trailing: DropdownButton<ThemeMode>(
                    value: widget.themeMode,
                    items: const [
                      DropdownMenuItem(value: ThemeMode.system, child: Text('System')),
                      DropdownMenuItem(value: ThemeMode.light, child: Text('Light')),
                      DropdownMenuItem(value: ThemeMode.dark, child: Text('Dark')),
                    ],
                    onChanged: (v) {
                      if (v != null) widget.onThemeChanged(v);
                    },
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  title: const Text('Language'),
                  subtitle: const Text('English active; Hindi & Marathi ARB ready'),
                  trailing: DropdownButton<String>(
                    value: widget.localeCode,
                    items: const [
                      DropdownMenuItem(value: 'en', child: Text('English')),
                      DropdownMenuItem(value: 'hi', child: Text('हिन्दी')),
                      DropdownMenuItem(value: 'mr', child: Text('मराठी')),
                    ],
                    onChanged: (v) {
                      if (v != null) widget.onLocaleChanged(v);
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('API Connection',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(widget.apiBaseUrl),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Privacy & Safety',
                      style: TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  const Text(
                    '• Helps reduce accident risk; never guarantees accident prevention.\n'
                    '• Faces and number plates must be blurred before public display.\n'
                    '• Rain, fog, night, and water-filled detection are targets to test.\n'
                    '• Final product uses the external mounted device; phone sensors are for prototyping.',
                    style: TextStyle(fontSize: 13, height: 1.45),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: widget.onDeleteData,
                    icon: const Icon(Icons.delete_forever_outlined),
                    label: const Text('Delete My Data'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
