import 'package:flutter/material.dart';

/// Placeholder used when the HTML preview add-on is not installed. The add-on replaces this file with a real web view.
class HtmlPreviewScreen extends StatelessWidget {
  final String title;
  final String html;
  const HtmlPreviewScreen({super.key, required this.title, required this.html});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(title, overflow: TextOverflow.ellipsis)),
      body: const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Showing HTML as a web page needs the HTML preview add-on, which is not part of this build. You can still read and edit the code in the editor.',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    );
  }
}
