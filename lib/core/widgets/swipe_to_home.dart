import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_cubit.dart';
import 'package:sheetal_icecream/features/shell/cubit/shell_state.dart';

/// Allows sliding left-to-right anywhere on secondary tab screens
/// (Profile, Cart, Wishlist) to smoothly return to the Home tab.
class SwipeToHome extends StatelessWidget {
  const SwipeToHome({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragEnd: (details) {
        final velocity = details.primaryVelocity ?? 0;
        if (velocity > 280) {
          context.read<ShellCubit>().select(AppTab.home);
        }
      },
      child: child,
    );
  }
}
