// The app's navigator, in its own file so a call can put itself in front of
// whatever the person is looking at without the call code depending on the app
// widget.
import 'package:flutter/widgets.dart';

/// The one navigator this app runs.
final GlobalKey<NavigatorState> nabdNavigator = GlobalKey<NavigatorState>();
