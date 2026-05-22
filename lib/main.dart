// lib/main.dart
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import 'view/game_2048_view.dart';
import 'viewmodel/game_2048_vm.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MultiProvider(
      providers: [
        ChangeNotifierProvider<Game2048ViewModel>(
          create: (_) => Game2048ViewModel(),
        ),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        title: '2048',
        theme: ThemeData(useMaterial3: true), // optional
        home: const Game2048View(),
      ),
    );
  }
}
