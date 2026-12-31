import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../ar_racing/application/rally_diagnostics.dart';

import '../../ar_racing/application/saved_worlds.dart';
import '../application/auth_controller.dart';
import 'login_screen.dart';

typedef AuthenticatedChildBuilder =
    Widget Function(BuildContext context, AuthController controller);

final class AuthGate extends StatelessWidget {
  const AuthGate({required this.controller, required this.builder, super.key});

  final AuthController controller;
  final AuthenticatedChildBuilder builder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.status == AuthStatus.loggedOut &&
            controller.isSupabaseConfigured) {
          return LoginScreen(controller: controller);
        }

        return builder(context, controller);
      },
    );
  }
}

final class AccountEntryButton extends StatefulWidget {
  const AccountEntryButton({required this.controller, this.vehicle, super.key});

  final String? vehicle;

  final AuthController controller;

  @override
  State<AccountEntryButton> createState() => _AccountEntryButtonState();
}

class _AccountEntryButtonState extends State<AccountEntryButton> {
  List<String> _worlds = const [];

  @override
  void initState() {
    super.initState();
    SavedWorlds.list().then((worlds) {
      if (mounted) setState(() => _worlds = worlds);
    });
  }

  Future<void> _select(String value) async {
    if (value == 'records') {
      await showRallyRecords();
      return;
    }
    final opened = await SavedWorlds.open(value, widget.vehicle);
    if (!opened && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Welt konnte nicht geöffnet werden.')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const Key('account-entry-button'),
      tooltip: 'Profil',
      position: PopupMenuPosition.under,
      color: const Color(0xff21162e),
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Colors.white, width: 2),
      ),
      onSelected: _select,
      itemBuilder: (_) => [
        if (!kIsWeb && defaultTargetPlatform == TargetPlatform.iOS)
          const PopupMenuItem(
            value: SavedWorlds.livingRoom,
            child: Row(
              children: [
                Icon(Icons.weekend, color: Colors.cyanAccent),
                SizedBox(width: 12),
                Text(
                  'Wohnzimmer',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        for (final (index, id) in _worlds.indexed)
          PopupMenuItem(
            value: id,
            child: Row(
              children: [
                const Icon(Icons.public, color: Colors.cyanAccent),
                const SizedBox(width: 12),
                Text(
                  'Godot-Welt ${index + 1}',
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        const PopupMenuItem(
          value: 'records',
          child: Row(
            children: [
              Icon(Icons.emoji_events, color: Color(0xffffdc45)),
              SizedBox(width: 12),
              Text(
                'REKORDE',
                style: TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                ),
              ),
            ],
          ),
        ),
      ],
      child: const Material(
        color: Color(0xff21162e),
        shape: CircleBorder(side: BorderSide(color: Colors.white, width: 2)),
        elevation: 5,
        child: SizedBox.square(
          dimension: 48,
          child: Icon(Icons.account_circle, color: Colors.white),
        ),
      ),
    );
  }
}
