import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/config.dart';
import 'app/router.dart';
import 'app/theme.dart';
import 'core/session.dart';
import 'data/api.dart';
import 'data/operation_api.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  usePathUrlStrategy();
  final problem = AppConfig.problem;
  if (problem != null) {
    return runApp(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: Padding(padding: const EdgeInsets.all(24), child: Text(problem)),
          ),
        ),
      ),
    );
  }
  await Supabase.initialize(url: AppConfig.supabaseUrl, publishableKey: AppConfig.supabaseKey);
  final client = Supabase.instance.client;
  runApp(OficinaApp(api: Api(client), operation: OperationApi(client), session: SessionController(client)));
}

class OficinaApp extends StatefulWidget {
  const OficinaApp({super.key, required this.api, required this.operation, required this.session});
  final Api api;
  final OperationApi operation;
  final SessionController session;

  @override
  State<OficinaApp> createState() => _OficinaAppState();
}

class _OficinaAppState extends State<OficinaApp> {
  late final _router = buildRouter(widget.session);

  @override
  Widget build(BuildContext context) => MultiProvider(
    providers: [
      Provider.value(value: widget.api),
      Provider.value(value: widget.operation),
      ChangeNotifierProvider.value(value: widget.session),
    ],
    child: MaterialApp.router(
      title: 'Oficina 360',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      locale: const Locale('pt', 'BR'),
      supportedLocales: const [Locale('pt', 'BR')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: _router,
    ),
  );
}
