// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../models/api_request.dart';
import '../utils/json_formatter.dart';
import 'inspector_theme.dart';
import 'json_viewer.dart';

/// Displays request or response bodies (virtualized JSON tree, multipart form
/// fields + file metadata, virtualized raw text lines, stream/truncation banners).
class InspectorBodyViewer extends StatefulWidget {
  const InspectorBodyViewer({
    super.key,
    required this.body,
    required this.palette,
    this.isTruncated = false,
    this.isStream = false,
    this.isMultipart = false,
    this.files = const <MultipartFileMetadata>[],
    this.emptyMessage = 'No payload body',
  });

  final dynamic body;
  final InspectorPalette palette;
  final bool isTruncated;
  final bool isStream;
  final bool isMultipart;
  final List<MultipartFileMetadata> files;
  final String emptyMessage;

  @override
  State<InspectorBodyViewer> createState() => _InspectorBodyViewerState();
}

class _InspectorBodyViewerState extends State<InspectorBodyViewer> {
  bool _copied = false;
  late bool _isStructuredJson;
  List<String>? _rawLines;

  @override
  void initState() {
    super.initState();
    _recomputeBodyShape();
  }

  @override
  void didUpdateWidget(covariant InspectorBodyViewer oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.body, widget.body)) {
      _recomputeBodyShape();
    }
  }

  void _recomputeBodyShape() {
    final b = widget.body;
    _isStructuredJson = (b is Map || b is List) ||
        (!widget.isTruncated && JsonFormatter.isJson(b));
    _rawLines =
        !_isStructuredJson && b != null ? b.toString().split('\n') : null;
  }

  Future<void> _copyRaw(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(seconds: 2), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    final hasBody = widget.body != null &&
        !(widget.body is String && (widget.body as String).isEmpty) &&
        !(widget.body is Map && (widget.body as Map).isEmpty) &&
        !(widget.body is List && (widget.body as List).isEmpty);

    if (!hasBody && widget.files.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.inbox_outlined, size: 36, color: p.textMuted),
            const SizedBox(height: 8),
            Text(
              widget.emptyMessage,
              style: TextStyle(color: p.textMuted, fontSize: 13),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (widget.isTruncated)
          _BannerNotice(
            icon: Icons.warning_amber_rounded,
            color: p.warning,
            text: 'Large payload bounded for smooth 60fps UI performance.',
          ),
        if (widget.isStream)
          _BannerNotice(
            icon: Icons.stream,
            color: p.accent,
            text:
                'Streamed response — metadata captured without buffering full stream.',
          ),
        if (widget.isMultipart && widget.files.isNotEmpty)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'UPLOADED FILES (${widget.files.length})',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.6,
                    color: p.textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: widget.files.map((file) {
                    return Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: p.surfaceElevated,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Icon(
                            Icons.attach_file,
                            size: 16,
                            color: p.purple,
                          ),
                          const SizedBox(width: 6),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: <Widget>[
                              Text(
                                file.filename ?? file.fieldName,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.textPrimary,
                                ),
                              ),
                              Text(
                                'field: ${file.fieldName} • '
                                '${file.contentType ?? 'unknown'} • '
                                '${JsonFormatter.formatBytes(file.length)}',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: p.textMuted,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  }).toList(growable: false),
                ),
              ],
            ),
          ),
        if (hasBody)
          Expanded(
            child: _isStructuredJson
                ? InspectorJsonViewer(
                    data: widget.body,
                    palette: p,
                  )
                : _buildRawTextBody(widget.body.toString(), p),
          ),
      ],
    );
  }

  Widget _buildRawTextBody(String fullText, InspectorPalette p) {
    final lines = _rawLines ?? fullText.split('\n');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            color: p.surface,
            border: Border(bottom: BorderSide(color: p.border)),
          ),
          child: Row(
            children: <Widget>[
              Text(
                'RAW PAYLOAD (${lines.length} lines)',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: p.textMuted,
                  letterSpacing: 0.5,
                ),
              ),
              const Spacer(),
              TextButton.icon(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  foregroundColor: _copied ? p.success : p.accent,
                ),
                onPressed: () => _copyRaw(fullText),
                icon: Icon(_copied ? Icons.check : Icons.copy, size: 14),
                label: Text(_copied ? 'Copied' : 'Copy'),
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            color: p.codeBackground,
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: lines.length,
              itemBuilder: (context, index) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 1.5),
                child: Text(
                  lines[index],
                  style: InspectorPalette.monoStyle.copyWith(
                    fontSize: 12,
                    height: 1.4,
                    color: p.textPrimary,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _BannerNotice extends StatelessWidget {
  const _BannerNotice({
    required this.icon,
    required this.color,
    required this.text,
  });

  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      color: color.withValues(alpha: 0.14),
      child: Row(
        children: <Widget>[
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
