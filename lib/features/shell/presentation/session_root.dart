import 'package:flutter/material.dart';
import 'package:sheetal_icecream/features/shell/presentation/app_shell.dart';

/// Customer app entry after splash/auth — shopping shell only.
/// Admin lives in the Sheetal Store app (`sheetal_stores`).
class SessionRoot extends StatelessWidget {
  const SessionRoot({super.key});

  @override
  Widget build(BuildContext context) => const AppShell();
}
