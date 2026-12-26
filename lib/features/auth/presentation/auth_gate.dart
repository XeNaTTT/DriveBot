import 'package:flutter/material.dart';

import '../../ar_racing/application/rally_diagnostics.dart';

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

final class AccountEntryButton extends StatelessWidget {
  const AccountEntryButton({required this.controller, super.key});

  final AuthController controller;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const Key('account-entry-button'),
      tooltip: 'Rekorde',
      position: PopupMenuPosition.under,
      color: const Color(0xff21162e),
      elevation: 8,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: const BorderSide(color: Colors.white, width: 2),
      ),
      onSelected: (_) => showRallyRecords(),
      itemBuilder: (_) => const [
        PopupMenuItem(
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
