import 'package:flutter/material.dart';

import 'assistant_page.dart';
import 'health_page.dart';
import 'home_page.dart';
import 'map_page.dart';
import 'mission_page.dart';
import 'resources_page.dart';
import 'splash_screen.dart';
import 'tasks_page.dart';

void main() => runApp(const DesertGuardianApp());

class DesertGuardianApp extends StatelessWidget {
  const DesertGuardianApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Desert Guardian',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF17232F),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFB6E3FA),
          secondary: Color(0xFFF0B07D),
          surface: Color(0xFF243240),
          onSurface: Color(0xFFFFFAF4),
        ),
        inputDecorationTheme: const InputDecorationTheme(
          border: OutlineInputBorder(),
        ),
      ),
      builder: (context, child) {
        return _MobileLayout(
          child: child ?? const SizedBox.shrink(),
        );
      },
      home: const SplashScreen(child: ExplorerShell()),
    );
  }
}

class _MobileLayout extends StatelessWidget {
  const _MobileLayout({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    const phoneSize = Size(390, 844);

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 600) {
          return child;
        }

        return ColoredBox(
          color: const Color(0xFF101A23),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: SizedBox(
                    width: phoneSize.width,
                    height: phoneSize.height,
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(28),
                      child: MediaQuery(
                        data: media.copyWith(size: phoneSize),
                        child: child,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class ExplorerShell extends StatefulWidget {
  const ExplorerShell({super.key});

  @override
  State<ExplorerShell> createState() => _ExplorerShellState();
}

class _ExplorerShellState extends State<ExplorerShell> {
  int _index = 0;

  void _select(int index) {
    setState(() => _index = index);
  }

  @override
  Widget build(BuildContext context) {
    final page = switch (_index) {
      1 => const MissionPage(),
      2 => const HealthPage(),
      3 => const ResourcesPage(),
      4 => const MapPage(),
      5 => const TasksPage(),
      6 => const AssistantPage(),
      _ => HomePage(
          onMission: () => _select(1),
          onHealth: () => _select(2),
        ),
    };

    return Scaffold(
      body: SizedBox.expand(child: page),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF192633),
        indicatorColor: const Color(0xFF3B586C),
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        selectedIndex: _index,
        onDestinationSelected: _select,
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            label: 'Accueil',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            label: 'Mission',
          ),
          NavigationDestination(
            icon: Icon(Icons.favorite_border),
            label: 'Santé',
          ),
          NavigationDestination(
            icon: Icon(Icons.water_drop_outlined),
            label: 'Ressources',
          ),
          NavigationDestination(
            icon: Icon(Icons.map_outlined),
            label: 'Carte',
          ),
          NavigationDestination(
            icon: Icon(Icons.checklist),
            label: 'Tâches',
          ),
          NavigationDestination(
            icon: Icon(Icons.auto_awesome_outlined),
            label: 'Assistant',
          ),
        ],
      ),
    );
  }
}