import 'package:material_ui/material_ui.dart';
import 'package:flutter_lucide/flutter_lucide.dart';

import '../models/media_item.dart';
import 'app_ui/app_ui_scope.dart';
import 'home/home_design.dart';
import 'theme_backdrop.dart';

/// Searchable multi-select chapter picker shared by the text and audio offline
/// download panels. Mirrors the detail page's directory sheet (search by title
/// or ordinal, reverse sort) and returns the selected chapters in book order.
Future<List<Chapter>?> showChapterMultiSelectSheet(
  BuildContext context, {
  required List<Chapter> chapters,
  String chapterUnit = '章',
  String title = '选择章节',
}) {
  final palette = HomePalette.of(context);
  final topRadius = palette.custom != null
      ? HomePalette.panelRadiusOf(context)
      : palette.isArchive && AppUiScope.isAvailable(context)
      ? 8.0
      : palette.isMinimal
      ? 22.0
      : 28.0;
  final panelCustomized =
      ThemeContainerSurface.activeSpecOf(context, 'panel') != null;
  return showModalBottomSheet<List<Chapter>>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: panelCustomized
        ? Colors.transparent
        : homeSheetColor(palette),
    barrierColor: Colors.black.withValues(alpha: 0.42),
    clipBehavior: Clip.antiAlias,
    shape: homeSheetShape(palette, top: topRadius),
    sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
        ? AnimationStyle.noAnimation
        : const AnimationStyle(
            duration: Duration(milliseconds: 320),
            reverseDuration: Duration(milliseconds: 240),
          ),
    builder: (context) => ThemeContainerSurface(
      slot: 'panel',
      surfaceColor: homeSheetColor(palette),
      borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius)),
      child: ChapterMultiSelectSheet(
        chapters: chapters,
        chapterUnit: chapterUnit,
        title: title,
      ),
    ),
  );
}

class ChapterMultiSelectSheet extends StatefulWidget {
  final List<Chapter> chapters;
  final String chapterUnit;
  final String title;

  const ChapterMultiSelectSheet({
    super.key,
    required this.chapters,
    this.chapterUnit = '章',
    this.title = '选择章节',
  });

  @override
  State<ChapterMultiSelectSheet> createState() =>
      _ChapterMultiSelectSheetState();
}

class _ChapterMultiSelectSheetState extends State<ChapterMultiSelectSheet> {
  final _search = TextEditingController();
  final Set<String> _selected = {};
  bool _reversed = false;
  late List<int> _visible;

  @override
  void initState() {
    super.initState();
    _filter();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _filter() {
    final query = _search.text.trim().toLowerCase();
    final ordinal = int.tryParse(query);
    _visible = [
      for (var index = 0; index < widget.chapters.length; index++)
        if (query.isEmpty ||
            (ordinal != null
                ? index + 1 == ordinal
                : widget.chapters[index].title.toLowerCase().contains(query) ||
                      widget.chapters[index].volumeName.toLowerCase().contains(
                        query,
                      )))
          index,
    ];
    if (_reversed) _visible = _visible.reversed.toList(growable: false);
  }

  void _clearSearch() {
    _search.clear();
    setState(_filter);
  }

  void _toggle(int index) {
    final id = widget.chapters[index].itemId;
    setState(() {
      if (!_selected.add(id)) _selected.remove(id);
    });
  }

  bool get _allVisibleSelected =>
      _visible.isNotEmpty &&
      _visible.every((index) => _selected.contains(widget.chapters[index].itemId));

  void _toggleVisible() {
    final select = !_allVisibleSelected;
    setState(() {
      for (final index in _visible) {
        final id = widget.chapters[index].itemId;
        if (select) {
          _selected.add(id);
        } else {
          _selected.remove(id);
        }
      }
    });
  }

  List<Chapter> get _selectionInOrder => [
    for (final chapter in widget.chapters)
      if (_selected.contains(chapter.itemId)) chapter,
  ];

  @override
  Widget build(BuildContext context) {
    final palette = HomePalette.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.88,
        minChildSize: 0.45,
        maxChildSize: 0.96,
        builder: (context, controller) => Column(
          children: [
            Expanded(
              child: CustomScrollView(
                key: const Key('chapter_select_scroll'),
                controller: controller,
                keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
                slivers: [
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Center(
                            child: Container(
                              width: 32,
                              height: 4,
                              decoration: BoxDecoration(
                                color: palette.line,
                                borderRadius: BorderRadius.circular(4),
                              ),
                            ),
                          ),
                          const SizedBox(height: 16),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  widget.title,
                                  style: TextStyle(
                                    color: palette.ink,
                                    fontSize: 25,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                              IconButton(
                                key: const Key('chapter_select_close'),
                                tooltip: '关闭',
                                onPressed: () => Navigator.pop(context),
                                style: IconButton.styleFrom(
                                  backgroundColor: palette.soft,
                                  foregroundColor: palette.ink,
                                ),
                                icon: const Icon(LucideIcons.x, size: 20),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Text(
                            '已选 ${_selected.length} / ${widget.chapters.length} ${widget.chapterUnit}',
                            style: TextStyle(color: palette.muted, fontSize: 12),
                          ),
                          const SizedBox(height: 20),
                          TextField(
                            key: const Key('chapter_select_search'),
                            controller: _search,
                            onChanged: (_) => setState(_filter),
                            onSubmitted: (_) => FocusScope.of(context).unfocus(),
                            textInputAction: TextInputAction.search,
                            style: TextStyle(color: palette.ink, fontSize: 14),
                            decoration: InputDecoration(
                              hintText: '搜索章节名称或序号',
                              hintStyle: TextStyle(color: palette.muted),
                              filled: true,
                              fillColor:
                                  palette.isMinimal ||
                                      (palette.isArchive &&
                                          AppUiScope.isAvailable(context))
                                  ? palette.surface
                                  : palette.soft,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 14,
                                vertical: 14,
                              ),
                              prefixIcon: Icon(
                                LucideIcons.search,
                                size: 19,
                                color: palette.muted,
                              ),
                              suffixIcon: _search.text.isEmpty
                                  ? null
                                  : IconButton(
                                      tooltip: '清空搜索',
                                      onPressed: _clearSearch,
                                      icon: Icon(
                                        LucideIcons.x,
                                        size: 18,
                                        color: palette.muted,
                                      ),
                                    ),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  palette.isArchive && AppUiScope.isAvailable(context)
                                      ? 4
                                      : 16,
                                ),
                                borderSide:
                                    palette.isMinimal ||
                                        (palette.isArchive &&
                                            AppUiScope.isAvailable(context))
                                    ? BorderSide(
                                        color: palette.line,
                                        width: palette.eink ? 1 : 0.6,
                                      )
                                    : BorderSide.none,
                              ),
                              enabledBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  palette.isArchive && AppUiScope.isAvailable(context)
                                      ? 4
                                      : 16,
                                ),
                                borderSide:
                                    palette.isMinimal ||
                                        (palette.isArchive &&
                                            AppUiScope.isAvailable(context))
                                    ? BorderSide(
                                        color: palette.line,
                                        width: palette.eink ? 1 : 0.6,
                                      )
                                    : BorderSide.none,
                              ),
                              focusedBorder: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(
                                  palette.isArchive && AppUiScope.isAvailable(context)
                                      ? 4
                                      : 16,
                                ),
                                borderSide: BorderSide(
                                  color: palette.isArchive
                                      ? palette.ink
                                      : palette.accentText,
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  _search.text.trim().isEmpty
                                      ? '全部章节'
                                      : '找到 ${_visible.length} ${widget.chapterUnit}',
                                  style: TextStyle(
                                    color: palette.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ),
                              TextButton(
                                key: const Key('chapter_select_all'),
                                onPressed: _visible.isEmpty
                                    ? null
                                    : _toggleVisible,
                                style: TextButton.styleFrom(
                                  foregroundColor: palette.accentText,
                                  minimumSize: const Size(48, 48),
                                ),
                                child: Text(
                                  _allVisibleSelected ? '取消全选' : '全选',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                              TextButton.icon(
                                key: const Key('chapter_select_sort'),
                                onPressed: () => setState(() {
                                  _reversed = !_reversed;
                                  _filter();
                                }),
                                style: TextButton.styleFrom(
                                  foregroundColor: palette.ink,
                                  minimumSize: const Size(48, 48),
                                ),
                                icon: Icon(
                                  _reversed
                                      ? LucideIcons.arrow_up
                                      : LucideIcons.arrow_down,
                                  size: 16,
                                ),
                                label: Text(
                                  _reversed ? '倒序' : '正序',
                                  style: const TextStyle(fontSize: 12),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_visible.isEmpty)
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 28,
                          vertical: 40,
                        ),
                        child: Column(
                          children: [
                            Icon(
                              LucideIcons.search,
                              color: palette.muted,
                              size: 30,
                            ),
                            const SizedBox(height: 14),
                            Text(
                              '没有找到匹配章节',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: palette.ink, fontSize: 16),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              '换个名称，或输入章节序号',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: palette.muted, fontSize: 12),
                            ),
                            TextButton(
                              onPressed: _clearSearch,
                              style: TextButton.styleFrom(
                                foregroundColor: palette.accentText,
                              ),
                              child: const Text('清空搜索'),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 20),
                      sliver: SliverList.builder(
                        itemCount: _visible.length,
                        itemBuilder: (context, position) {
                          final index = _visible[position];
                          final chapter = widget.chapters[index];
                          final selected = _selected.contains(chapter.itemId);
                          final showVolume =
                              chapter.volumeName.isNotEmpty &&
                              (position == 0 ||
                                  chapter.volumeName !=
                                      widget
                                          .chapters[_visible[position - 1]]
                                          .volumeName);
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              if (showVolume)
                                Padding(
                                  padding: const EdgeInsets.fromLTRB(
                                    14,
                                    20,
                                    14,
                                    10,
                                  ),
                                  child: Text(
                                    chapter.volumeName,
                                    style: TextStyle(
                                      color: palette.accentText,
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      height: 1.5,
                                    ),
                                  ),
                                ),
                              HomePressable(
                                key: ValueKey(
                                  'chapter_select_chapter_${chapter.itemId}',
                                ),
                                onTap: () => _toggle(index),
                                borderRadius: BorderRadius.circular(4),
                                child: Container(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 9,
                                  ),
                                  decoration: BoxDecoration(
                                    border: Border(
                                      bottom: BorderSide(color: palette.line),
                                    ),
                                  ),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          chapter.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: selected
                                                ? palette.accentText
                                                : palette.ink,
                                            fontSize: 13,
                                            fontWeight: selected
                                                ? FontWeight.w600
                                                : FontWeight.w400,
                                            height: 1.5,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Icon(
                                        selected
                                            ? LucideIcons.circle_check
                                            : LucideIcons.circle,
                                        size: 20,
                                        color: selected
                                            ? palette.accentText
                                            : palette.muted,
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          );
                        },
                      ),
                    ),
                  const SliverToBoxAdapter(child: SizedBox(height: 16)),
                ],
              ),
            ),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('chapter_select_confirm'),
                    onPressed: _selected.isEmpty
                        ? null
                        : () => Navigator.pop(context, _selectionInOrder),
                    child: Text(
                      _selected.isEmpty
                          ? '请选择章节'
                          : '确定 (${_selected.length})',
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
