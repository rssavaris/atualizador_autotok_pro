import 'package:flutter/material.dart';

import 'ui/home_screen.dart';

void main() {
  runApp(const AtualizadorApp());
}

class AtualizadorApp extends StatelessWidget {
  const AtualizadorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Atualizador AutoTok Pro',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF0B5B96)),
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}