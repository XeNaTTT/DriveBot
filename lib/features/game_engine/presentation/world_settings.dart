import 'package:flutter/material.dart';
import '../domain/world.dart';

Future<GameWorld?> chooseWorld(BuildContext context) => showDialog<GameWorld>(
  context: context,
  builder: (context) => SimpleDialog(
    backgroundColor: const Color(0xff21162e),
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(20),
      side: const BorderSide(color: Colors.white, width: 2),
    ),
    title: const Text(
      'SPIELWELT',
      style: TextStyle(
        color: Color(0xffffdc45),
        fontWeight: FontWeight.w900,
        fontStyle: FontStyle.italic,
      ),
    ),
    children: [
      for (final world in GameWorld.values)
        ListTile(
          leading: Icon(
            world == GameWorld.ar ? Icons.view_in_ar : Icons.landscape,
            color: const Color(0xff40ffca),
          ),
          title: Text(
            world == GameWorld.ar ? 'AR WORLD' : 'DIGITAL WORLD – BETA',
            style: const TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w900,
            ),
          ),
          subtitle: Text(
            world == GameWorld.ar
                ? 'Deine echte Umgebung'
                : 'Deine digitale Spielwelt · separate Test-App',
            style: const TextStyle(color: Colors.white70),
          ),
          onTap: () => Navigator.pop(context, world),
        ),
    ],
  ),
);
