import 'package:flutter/widgets.dart';

/// The app is designed for a phone held upright, 360 wide. Turned on its
/// side the phone is about 800 wide and only 360 tall, so the design keeps
/// its upright size (measured by the phone's short side) and the extra width
/// shows more: more photos in a row, more people, the tabs down the side.
double designScale(BuildContext context) => MediaQuery.sizeOf(context).shortestSide / 360;

/// Whether the phone is on its side.
bool isLandscape(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.width > s.height;
}

/// How wide the tabs are when they run down the side.
const sideRailWidth = 92.0;
