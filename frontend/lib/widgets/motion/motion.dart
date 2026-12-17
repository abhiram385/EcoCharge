import 'package:flutter/material.dart';

/// Animation length, or nothing at all when the user has asked their device to
/// reduce motion.
Duration motionDuration(BuildContext context, int milliseconds) =>
    MediaQuery.of(context).disableAnimations ? Duration.zero : Duration(milliseconds: milliseconds);
