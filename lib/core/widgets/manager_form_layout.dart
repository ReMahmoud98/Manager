import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

class ManagerFormLayout extends StatelessWidget {
  const ManagerFormLayout({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
    this.footer,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;
  final String? footer;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: AppTheme.canvas,
      child: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final compact = constraints.maxWidth < 480;
            final short = constraints.maxHeight < 720;
            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.symmetric(
                horizontal: compact ? 18 : 28,
                vertical: short ? 16 : 28,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 470),
                  child: SizedBox(
                    width: double.infinity,
                    child: Card(
                      child: Padding(
                        padding: EdgeInsets.all(
                          compact ? (short ? 18 : 22) : (short ? 24 : 32),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Center(
                              child: Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  color: AppTheme.softBlue,
                                  borderRadius: BorderRadius.circular(17),
                                ),
                                child: Icon(
                                  icon,
                                  color: AppTheme.primary,
                                  size: 27,
                                ),
                              ),
                            ),
                            SizedBox(height: short ? 14 : 20),
                            Text(
                              title,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppTheme.ink,
                                fontWeight: FontWeight.w800,
                                fontSize: 22,
                              ),
                            ),
                            SizedBox(height: short ? 5 : 7),
                            Text(
                              subtitle,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                color: AppTheme.muted,
                                fontSize: 12,
                                height: 1.5,
                              ),
                            ),
                            SizedBox(height: short ? 18 : 26),
                            child,
                            if (footer != null) ...[
                              SizedBox(height: short ? 16 : 22),
                              Text(
                                footer!,
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  color: AppTheme.muted,
                                  fontSize: 11,
                                  height: 1.5,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
