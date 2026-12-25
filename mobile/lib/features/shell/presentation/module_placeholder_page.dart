import 'package:material_ui/material_ui.dart';

import '../../../core/theme/seas_theme.dart';
import '../domain/module_definition.dart';

class ModulePlaceholderPage extends StatelessWidget {
  const ModulePlaceholderPage({
    required this.module,
    super.key,
  });

  final ModuleDefinition module;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(module.icon, size: 46, color: SeasColors.teal),
                const SizedBox(height: 18),
                Text(
                  module.title,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        color: SeasColors.navy,
                        fontWeight: FontWeight.w800,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  module.description,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: SeasColors.muted),
                ),
                const SizedBox(height: 20),
                const DecoratedBox(
                  decoration: BoxDecoration(
                    color: Color(0xFFFFF7E6),
                    borderRadius: BorderRadius.all(Radius.circular(10)),
                  ),
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                    child: Text(
                      'هذه الوحدة ضمن خطة التنفيذ، ولم تُربط عملياتها التشغيلية بعد.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Color(0xFF8A5B12)),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
