import 'package:flutter/material.dart';

import 'account_sync.dart';

class EditAccountProfile extends StatefulWidget {
  const EditAccountProfile(this.account, {super.key});
  final AccountSync account;

  @override
  State<EditAccountProfile> createState() => _EditAccountProfileState();
}

class _EditAccountProfileState extends State<EditAccountProfile> {
  final form = GlobalKey<FormState>();
  final name = TextEditingController();
  final bio = TextEditingController();
  final location = TextEditingController();
  final website = TextEditingController();
  bool discoverable = false;
  bool saving = false;
  String? error;

  late final Future<void> profile = loadProfile();
  Future<void> loadProfile() async {
    final data = await widget.account.readProfile();
    if (!mounted) return;
    name.text = data?['display_name'] as String? ?? '';
    bio.text = data?['bio'] as String? ?? '';
    location.text = data?['location'] as String? ?? '';
    website.text = data?['website'] as String? ?? '';
    discoverable = data?['discoverable'] == true;
  }

  Future<void> save() async {
    if (saving || !form.currentState!.validate()) return;
    setState(() {
      saving = true;
      error = null;
    });
    try {
      await widget.account.saveProfile({
        'display_name': name.text.trim(),
        'bio': bio.text.trim(),
        'location': location.text.trim(),
        'website': website.text.trim(),
        'discoverable': discoverable,
      });
      if (mounted) Navigator.pop(context, true);
    } catch (failure) {
      if (mounted)
        setState(() {
          saving = false;
          error = failure is StateError
              ? failure.message
              : 'Could not save your profile.';
        });
    }
  }

  @override
  void dispose() {
    for (final controller in [name, bio, location, website]) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: profile,
    builder: (context, snapshot) => AlertDialog(
      title: const Text('Edit profile'),
      content: SizedBox(
        width: 420,
        child: snapshot.hasError
            ? const Text(
                'Could not load your profile. Reopen this window to retry.',
              )
            : snapshot.connectionState != ConnectionState.done
            ? const LinearProgressIndicator()
            : Form(
                key: form,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      TextFormField(
                        controller: name,
                        maxLength: 50,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Display name',
                        ),
                        validator: (value) =>
                            discoverable && (value ?? '').trim().isEmpty
                            ? 'Set a display name to appear in search.'
                            : null,
                      ),
                      TextFormField(
                        controller: bio,
                        maxLength: 500,
                        maxLines: 3,
                        enabled: !saving,
                        decoration: const InputDecoration(labelText: 'Bio'),
                      ),
                      TextFormField(
                        controller: location,
                        maxLength: 80,
                        enabled: !saving,
                        decoration: const InputDecoration(
                          labelText: 'Location',
                        ),
                      ),
                      TextFormField(
                        controller: website,
                        maxLength: 250,
                        enabled: !saving,
                        decoration: const InputDecoration(labelText: 'Website'),
                        validator: (value) {
                          final address = (value ?? '').trim();
                          final url = Uri.tryParse(address);
                          return address.isEmpty ||
                                  (url?.scheme == 'https' &&
                                      url!.host.isNotEmpty)
                              ? null
                              : 'Enter a valid HTTPS address.';
                        },
                      ),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Show my name in friend search'),
                        subtitle: const Text(
                          'Only your display name is shown to people searching.',
                        ),
                        value: discoverable,
                        onChanged: saving
                            ? null
                            : (value) => setState(() => discoverable = value),
                      ),
                      if (error != null) Text(error!),
                    ],
                  ),
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed:
              saving ||
                  snapshot.hasError ||
                  snapshot.connectionState != ConnectionState.done
              ? null
              : save,
          child: const Text('Save profile'),
        ),
      ],
    ),
  );
}

class AccountFriends extends StatefulWidget {
  const AccountFriends(this.account, {super.key});
  final AccountSync account;

  @override
  State<AccountFriends> createState() => _AccountFriendsState();
}

class _AccountFriendsState extends State<AccountFriends> {
  final search = TextEditingController();
  List<SyncData> contacts = [];
  List<SyncData> results = [];
  bool busy = false;
  bool searched = false;
  String? error;

  @override
  void initState() {
    super.initState();
    run(() async {
      contacts = await widget.account.friends('list');
    });
  }

  @override
  void dispose() {
    search.dispose();
    super.dispose();
  }

  Future<void> run(Future<void> Function() work) async {
    if (busy) return;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      await work();
    } catch (failure) {
      if (mounted)
        error = failure is StateError
            ? failure.message
            : 'Could not reach Friends.';
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> find() async {
    final query = search.text.trim();
    if (query.length < 2) {
      setState(() {
        results = [];
        searched = false;
        error = 'Enter at least two characters.';
      });
      return;
    }
    await run(() async {
      results = await widget.account.friends('search', query: query);
      searched = true;
    });
  }

  void change(String action, SyncData entry) {
    run(() async {
      await widget.account.friends(action, target: entry['id'] as String);
      contacts = await widget.account.friends('list');
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Friends'),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            TextField(
              controller: search,
              maxLength: 50,
              enabled: !busy,
              decoration: InputDecoration(
                labelText: 'Search by display name',
                suffixIcon: IconButton(
                  onPressed: busy ? null : find,
                  tooltip: 'Search',
                  icon: const Icon(Icons.search),
                ),
              ),
              onSubmitted: (_) => find(),
            ),
            if (busy) const LinearProgressIndicator(),
            if (error != null) Text(error!),
            if (searched && results.isEmpty) const Text('No matching users.'),
            for (final entry in results)
              if (!contacts.any((contact) => contact['id'] == entry['id']))
                ListTile(
                  title: Text(entry['name'] as String),
                  trailing: TextButton(
                    onPressed: busy ? null : () => change('request', entry),
                    child: const Text('Add friend'),
                  ),
                ),
            const Divider(),
            if (contacts.isEmpty && !busy)
              const Text('No friends or requests yet.'),
            for (final entry in contacts)
              ListTile(
                title: Text(entry['name'] as String),
                subtitle: Text(switch (entry['status']) {
                  'incoming' => 'Received request',
                  'outgoing' => 'Request sent',
                  _ => 'Friend',
                }),
                trailing: PopupMenuButton<String>(
                  enabled: !busy,
                  tooltip: 'Friend actions',
                  onSelected: (action) => change(action, entry),
                  itemBuilder: (_) => [
                    if (entry['status'] == 'incoming')
                      const PopupMenuItem(
                        value: 'accept',
                        child: Text('Accept'),
                      ),
                    PopupMenuItem(
                      value: 'remove',
                      child: Text(switch (entry['status']) {
                        'incoming' => 'Decline',
                        'outgoing' => 'Cancel request',
                        _ => 'Remove friend',
                      }),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Close'),
      ),
    ],
  );
}
