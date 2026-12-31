import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';

/// Moldura das telas fora do painel (login, convite, avisos).
class AuthFrame extends StatelessWidget {
  const AuthFrame({super.key, required this.title, this.subtitle, required this.children});
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final form = Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(subtitle!, style: const TextStyle(color: AppColors.muted, height: 1.4)),
                ),
              const SizedBox(height: 28),
              ...children,
            ],
          ),
        ),
      ),
    );
    return Scaffold(
      body: LayoutBuilder(
        builder: (context, box) => box.maxWidth < 860
            ? Column(
                children: [
                  Container(
                    width: double.infinity,
                    color: AppColors.graphite,
                    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 18),
                    child: const SafeArea(bottom: false, child: Brand()),
                  ),
                  Expanded(child: form),
                ],
              )
            : Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: Container(
                      color: AppColors.graphite,
                      padding: const EdgeInsets.all(40),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Brand(),
                          Text(
                            'A oficina inteira\nno mesmo lugar.',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 36,
                              height: 1.2,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(flex: 3, child: form),
                ],
              ),
      ),
    );
  }
}

class Brand extends StatelessWidget {
  const Brand({super.key});

  @override
  Widget build(BuildContext context) => const Text.rich(
    TextSpan(
      children: [
        TextSpan(text: 'OFICINA '),
        TextSpan(
          text: '360',
          style: TextStyle(color: Color(0xFFFB923C)),
        ),
      ],
    ),
    style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w700),
  );
}
