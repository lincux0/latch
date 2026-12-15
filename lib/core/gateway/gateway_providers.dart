import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'host_console_gateway.dart';

final hostConsoleGatewayProvider = Provider<HostConsoleGateway>(
  (ref) => RustHostConsoleGateway(),
);
