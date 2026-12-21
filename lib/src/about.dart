import 'package:flutter/material.dart';

import 'native.dart';

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context).textTheme;
    return Scaffold(
      appBar: AppBar(title: const Text('אודות')),
      body: FutureBuilder<String>(
        future: Native.version(),
        builder: (context, v) => ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text('חיפוש תמונות', style: t.headlineSmall),
            Text('גרסה ${v.data ?? ''}', style: t.bodyMedium),
            const SizedBox(height: 16),
            const Text(
              'מחפש בגלריה לפי מה שרואים בתמונה, בעברית או באנגלית. '
              'הכל רץ בטלפון: התמונות לא יוצאות ממנו. האפליקציה רק מציעה תמונות למחיקה; '
              'תמונה נמחקת רק אחרי שבחרת אותה ואישרת בחלון של אנדרואיד.',
            ),
            const SizedBox(height: 16),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.memory_rounded),
              title: Text('מודל: Apple MobileCLIP-S0'),
              subtitle: Text('רץ על ONNX Runtime, בלי אינטרנט'),
            ),
            const ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.translate_rounded),
              title: Text('תרגום: מילון בטלפון, ובינה כשיש אינטרנט'),
              subtitle: Text(
                'מילים נפוצות מתורגמות ממילון שבטלפון, בלי אינטרנט. מילה שאינה במילון נשלחת לבדה '
                'לשרת תרגום (Cloudflare Workers AI), והתרגום נשמר בטלפון. התמונות לא יוצאות מהטלפון.',
              ),
            ),
            const SizedBox(height: 8),
            OutlinedButton.icon(
              icon: const Icon(Icons.description_outlined),
              label: const Text('רישיונות קוד פתוח'),
              onPressed: () =>
                  showLicensePage(context: context, applicationName: 'חיפוש תמונות', applicationVersion: v.data),
            ),
          ],
        ),
      ),
    );
  }
}
