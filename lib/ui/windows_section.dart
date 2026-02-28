import 'package:flutter/material.dart';

import 'config_screen.dart';
import 'update_screen.dart';

class WindowsSection extends StatefulWidget {
  const WindowsSection({super.key});

  @override
  State<WindowsSection> createState() => _WindowsSectionState();
}

class _WindowsSectionState extends State<WindowsSection> {
  int _selectedIndex = 0;

  final _pages = const [UpdateScreen(), ConfigScreen()];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _pages[_selectedIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.system_update_alt),
            label: 'Atualizar',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings),
            label: 'Configuracao',
          ),
        ],
      ),
    );
  }
}
