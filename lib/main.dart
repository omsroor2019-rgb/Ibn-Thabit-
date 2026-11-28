import 'package:flutter/material.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'ui/app.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ar', null);
  runApp(BinThabitApp(themeController: ThemeController()));
}
