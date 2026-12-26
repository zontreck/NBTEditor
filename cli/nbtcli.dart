import 'dart:io';

import 'package:nbteditor/cli.dart';

Future<void> main(List<String> args) async {
  exitCode = await runCli(args, stdout, stderr);
}
