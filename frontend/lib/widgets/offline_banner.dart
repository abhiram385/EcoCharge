import 'package:flutter/material.dart';
import '../services/connectivity_service.dart';
import '../theme/app_theme.dart';

/// Sits above every screen and shows a strip while the server is unreachable.
class OfflineBanner extends StatelessWidget {
  final Widget child;
  const OfflineBanner({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: ConnectivityService.instance,
      builder: (context, _) {
        final offline = !ConnectivityService.instance.isOnline;
        // The tree keeps the same shape either way, so switching modes never
        // rebuilds the screens from scratch.
        return Column(
          children: [
            if (offline)
              Material(
                color: AppColors.deepAzure,
                child: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 18),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'Offline mode: showing saved data, which may be out of date.',
                            style: TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                        TextButton(
                          onPressed: ConnectivityService.instance.probe,
                          child: const Text('Retry', style: TextStyle(color: Colors.white)),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              const SizedBox.shrink(),
            Expanded(
              child: MediaQuery.removePadding(
                context: context,
                removeTop: offline,
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}
