import 'dart:convert';

import 'package:campusconnect/app/app.dart';
import 'package:campusconnect/app/design.dart';
import 'package:campusconnect/core/api_client.dart';
import 'package:campusconnect/shared/widgets/pick_image.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class ClubGalleryScreen extends StatelessWidget {
  const ClubGalleryScreen({required this.clubId, super.key});

  final String clubId;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Club Gallery')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [ClubGallery(clubId: clubId, manage: true)],
      ),
    ),
  );
}

class ClubGallery extends StatefulWidget {
  const ClubGallery({required this.clubId, this.manage = false, super.key});

  final String clubId;
  final bool manage;

  @override
  State<ClubGallery> createState() => _ClubGalleryState();
}

class _ClubGalleryState extends State<ClubGallery> {
  static const _limit = 6;
  final _scroll = ScrollController();
  List<ClubGalleryPhoto>? _photos;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void didUpdateWidget(ClubGallery oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.clubId != oldWidget.clubId) {
      _photos = null;
      _error = null;
      _busy = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => _load());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted || _busy) return;
    final clubId = widget.clubId;
    final session = StudentSessionScope.of(context);
    await _runOperation(clubId, () async {
      final photos = await session.authenticated(
        (token) => session.api.clubGallery(token, clubId),
      );
      if (_isCurrent(clubId)) _photos = photos;
    });
  }

  Future<void> _save([ClubGalleryPhoto? photo]) async {
    if (_busy || !widget.manage) return;
    final clubId = widget.clubId;
    final session = StudentSessionScope.of(context);
    await _runOperation(clubId, () async {
      final image = await pickImage();
      if (image == null || !_isCurrent(clubId)) return;
      final saved = await session.authenticated(
        (token) => session.api.saveClubGalleryPhoto(
          token,
          clubId,
          image,
          imageId: photo?.id,
        ),
      );
      if (_isCurrent(clubId)) {
        _photos = [
          for (final item in _photos!)
            if (item.id != saved.id) item,
          saved,
        ]..sort((left, right) => left.position.compareTo(right.position));
      }
    });
  }

  Future<void> _remove(ClubGalleryPhoto photo) async {
    if (_busy || !widget.manage) return;
    final clubId = widget.clubId;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remove this photo?'),
        content: const Text('Students will no longer see it in the gallery.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true || widget.clubId != clubId || _busy) {
      return;
    }
    final session = StudentSessionScope.of(context);
    await _runOperation(clubId, () async {
      await session.authenticated(
        (token) => session.api.removeClubGalleryPhoto(token, clubId, photo.id),
      );
      if (_isCurrent(clubId)) {
        _photos = _photos!.where((item) => item.id != photo.id).toList();
      }
    });
  }

  bool _isCurrent(String clubId) => mounted && widget.clubId == clubId;

  Future<void> _runOperation(
    String clubId,
    Future<void> Function() action,
  ) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } on ApiFailure catch (error) {
      if (_isCurrent(clubId)) _error = error.message;
    } on PlatformException {
      if (_isCurrent(clubId)) _error = 'Choose a JPEG or PNG up to 512 KiB.';
    } catch (_) {
      if (_isCurrent(clubId)) {
        _error = 'Could not update the gallery. Try again.';
      }
    } finally {
      if (_isCurrent(clubId)) setState(() => _busy = false);
    }
  }

  void _preview(ClubGalleryPhoto photo, int index) {
    showDialog<void>(
      context: context,
      builder: (context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: IconButton(
                tooltip: 'Close photo preview',
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
            Flexible(
              child: AspectRatio(
                aspectRatio: 1,
                child: InteractiveViewer(
                  child: _GalleryImage(photo: photo, index: index),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = _photos;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!widget.manage)
          const CampusSectionHeader(
            title: 'Gallery',
            icon: Icons.photo_library_outlined,
          ),
        if (widget.manage && photos != null) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Text('${photos.length} of $_limit photos'),
              FilledButton.icon(
                onPressed: _busy || photos.length >= _limit ? null : _save,
                icon: const Icon(Icons.add_photo_alternate_outlined),
                label: const Text('Add photo'),
              ),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (_busy || (photos == null && _error == null))
          const LinearProgressIndicator(),
        if (_error != null)
          CampusFeedback(
            _error!,
            icon: Icons.error_outline,
            retry: photos == null ? _load : null,
            retryLabel: 'Retry gallery',
          ),
        if (photos != null && photos.isEmpty)
          const CampusFeedback(
            'No gallery photos yet.',
            icon: Icons.photo_library_outlined,
          ),
        if (photos != null && photos.isNotEmpty)
          SizedBox(
            height: widget.manage ? 178 : 130,
            child: Scrollbar(
              controller: _scroll,
              child: ListView.separated(
                controller: _scroll,
                scrollDirection: Axis.horizontal,
                itemCount: photos.length,
                separatorBuilder: (_, _) => const SizedBox(width: 8),
                itemBuilder: (context, index) {
                  final photo = photos[index];
                  return SizedBox(
                    key: ValueKey(photo.id),
                    width: 122,
                    child: Column(
                      children: [
                        ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: InkWell(
                            onTap: () => _preview(photo, index),
                            child: SizedBox.square(
                              dimension: 122,
                              child: _GalleryImage(
                                photo: photo,
                                index: index,
                                thumbnail: true,
                              ),
                            ),
                          ),
                        ),
                        if (widget.manage)
                          Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              IconButton(
                                tooltip: 'Replace photo ${index + 1}',
                                onPressed: _busy ? null : () => _save(photo),
                                icon: const Icon(Icons.edit_outlined),
                              ),
                              IconButton(
                                tooltip: 'Remove photo ${index + 1}',
                                onPressed: _busy ? null : () => _remove(photo),
                                icon: const Icon(Icons.delete_outline),
                              ),
                            ],
                          ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

class _GalleryImage extends StatelessWidget {
  const _GalleryImage({
    required this.photo,
    required this.index,
    this.thumbnail = false,
  });

  final ClubGalleryPhoto photo;
  final int index;
  final bool thumbnail;

  @override
  Widget build(BuildContext context) {
    const prefix = 'data:image/jpeg;base64,';
    const fallback = Center(child: Icon(Icons.broken_image_outlined));
    if (!photo.imageUrl.startsWith(prefix)) return fallback;
    try {
      return Image.memory(
        base64Decode(photo.imageUrl.substring(prefix.length)),
        fit: thumbnail ? BoxFit.cover : BoxFit.contain,
        cacheWidth: thumbnail ? 244 : null,
        semanticLabel: 'Club photo ${index + 1}',
        errorBuilder: (_, _, _) => fallback,
      );
    } on FormatException {
      return fallback;
    }
  }
}
