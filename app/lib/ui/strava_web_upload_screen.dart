import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import 'design/app_colors.dart';
import 'design/app_typography.dart';

/// In-app Strava upload page.
///
/// The app never talks to the Strava API: it hands Strava's own web uploader the
/// cached `.fit` file. Cookies live in the WebView's persistent profile, so the
/// user signs in once and only uploads after that.
///
/// `onShowFileChooser` is answered with the cached path directly, so tapping
/// Strava's "Choose Files" completes without a system picker.
class StravaWebUploadScreen extends StatefulWidget {
  final String fitPath;
  final String fileName;

  const StravaWebUploadScreen({
    super.key,
    required this.fitPath,
    required this.fileName,
  });

  @override
  State<StravaWebUploadScreen> createState() => _StravaWebUploadScreenState();
}

class _StravaWebUploadScreenState extends State<StravaWebUploadScreen> {
  static const _uploadUrl = 'https://www.strava.com/upload/select';
  static const _channel = MethodChannel('com.huaband.app/rfcomm');

  late final WebViewController _controller;
  bool _loading = true;
  bool _handedOff = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(context.palette.canvas)
      ..setNavigationDelegate(NavigationDelegate(
        onPageStarted: (_) {
          if (mounted) setState(() => _loading = true);
        },
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
        },
      ))
      ..loadRequest(Uri.parse(_uploadUrl));

    final platform = _controller.platform;
    if (platform is AndroidWebViewController) {
      platform.setOnShowFileSelector((params) async {
        // Strava's picker asks for .fit/.gz; hand it the file we already cached.
        if (!File(widget.fitPath).existsSync()) return const <String>[];
        return <String>[widget.fitPath];
      });
    }
  }

  Future<void> _openInBrowser() async {
    if (_handedOff) return;
    _handedOff = true;
    String saved = '';
    try {
      final bytes = await File(widget.fitPath).readAsBytes();
      saved = await _channel.invokeMethod<String>('saveToDownloads', {
            'bytes': bytes,
            'fileName': widget.fileName,
            'mimeType': 'application/octet-stream',
          }) ??
          '';
    } catch (_) {}
    try {
      await _channel.invokeMethod('openUrl', {'url': _uploadUrl});
    } catch (_) {}
    _handedOff = false;
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(saved.isEmpty
            ? 'Could not save the .fit for Chrome'
            : 'Saved $saved · pick it in the browser'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return Scaffold(
      backgroundColor: p.canvas,
      appBar: AppBar(
        backgroundColor: p.card,
        foregroundColor: p.textPrimary,
        title: Text('Upload to Strava', style: AppType.cardTitle(p.textPrimary)),
        actions: [
          TextButton.icon(
            onPressed: _openInBrowser,
            icon: Icon(Icons.open_in_browser_rounded,
                size: 18, color: p.accent),
            label: Text('Open in browser',
                style: AppType.caption(p.accent, size: 12)),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
        ],
      ),
    );
  }
}
