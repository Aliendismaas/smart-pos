import 'package:flutter/material.dart';

import 'browser.dart';

/// Shown instead of the app when it's open in another tab. The chosen
/// language isn't read yet, so it says it in both.
class AlreadyOpenApp extends StatelessWidget {
  const AlreadyOpenApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Trezora',
        debugShowCheckedModeBanner: false,
        home: Scaffold(
          backgroundColor: const Color(0xFFF5F5F7),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: const Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Trezora is open in another tab',
                      textAlign: TextAlign.center,
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
                    ),
                    SizedBox(height: 10),
                    Text(
                      'Use one tab at a time, so sales and stock stay right. '
                      'Close the other tab, then try again.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, height: 1.45),
                    ),
                    SizedBox(height: 16),
                    Text(
                      'Trezora imefunguliwa kwenye kichupo kingine. Funga '
                      'kichupo hicho, kisha jaribu tena.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 15, height: 1.45),
                    ),
                    SizedBox(height: 24),
                    FilledButton(
                      onPressed: reloadPage,
                      child: Text('Try again · Jaribu tena'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}
