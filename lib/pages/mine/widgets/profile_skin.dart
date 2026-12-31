import 'package:PiliPlus/pages/skins/store.dart';
import 'package:material_ui/material_ui.dart';

InstalledSkin? get activeProfileSkin {
  final skin = skins.current;
  return skin != null &&
          skin.enabled.contains('profile') &&
          skin.keys.contains('profile')
      ? skin
      : null;
}

// Both the safe area and the page share one sample. The weak key lets the
// palette go when a skin is removed, without storing a second copy on disk.
final _accents = Expando<Future<Color?>>('profile accent');
Future<Color?> _sample(InstalledSkin skin) async {
  try {
    final colors = await ColorScheme.fromImageProvider(
      provider: ResizeImage(
        FileImage(skin.file('profile')),
        width: 96,
        height: 64,
      ),
      dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
    );
    return colors.primary;
  } catch (_) {
    return null;
  }
}

class ProfileBackdrop extends StatelessWidget {
  const ProfileBackdrop({
    super.key,
    required this.skin,
    required this.child,
    this.safeArea = false,
  });
  final InstalledSkin skin;
  final Widget child;
  final bool safeArea;
  @override
  Widget build(BuildContext context) => FutureBuilder<Color?>(
    future: _accents[skin] ??= _sample(skin),
    builder: (context, snapshot) {
      final scheme = Theme.of(context).colorScheme;
      final dark = scheme.brightness == Brightness.dark;
      final hsl = HSLColor.fromColor(snapshot.data ?? scheme.primary);
      final accent = hsl
          .withLightness(dark ? 0.37 : 0.55)
          .withSaturation(hsl.saturation.clamp(0.32, 0.84))
          .toColor();
      Color wash(double amount) => Color.lerp(
        dark ? const Color(0xff0d121b) : Colors.white,
        accent,
        amount,
      )!;
      final top = wash(dark ? 0.40 : 0.32);
      if (safeArea) return ColoredBox(color: top, child: child);
      return DecoratedBox(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              top,
              top,
              wash(dark ? 0.28 : 0.21),
              wash(dark ? 0.18 : 0.12),
              wash(dark ? 0.34 : 0.26),
            ],
            stops: const [0, .08, .31, .72, 1],
          ),
        ),
        child: child,
      );
    },
  );
}

class ProfilePanel extends StatelessWidget {
  const ProfilePanel({
    super.key,
    required this.child,
    this.inset = EdgeInsets.zero,
  });
  final Widget child;
  final EdgeInsets inset;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final contrast = MediaQuery.highContrastOf(context);
    const radius = BorderRadius.all(Radius.circular(23));
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: dark ? 0.12 : 0.045),
              blurRadius: 16,
              offset: const Offset(0, 5),
            ),
          ],
        ),
        child: Material(
          shape: RoundedRectangleBorder(
            borderRadius: radius,
            side: BorderSide(
              color: Colors.white.withValues(alpha: dark ? 0.13 : 0.8),
            ),
          ),
          color: (dark ? const Color(0xff192331) : Colors.white).withValues(
            alpha: contrast
                ? 1
                : dark
                ? 0.82
                : 0.69,
          ),
          clipBehavior: Clip.antiAlias,
          child: Padding(padding: inset, child: child),
        ),
      ),
    );
  }
}

class ProfileCover extends StatelessWidget {
  const ProfileCover({super.key, required this.image, required this.child});
  final ImageProvider image;
  final Widget child;
  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final height = (box.maxWidth / 3).clamp(96.0, 188.0);
      return Stack(
        children: [
          SizedBox(
            height: height,
            width: double.infinity,
            child: ShaderMask(
              blendMode: BlendMode.dstIn,
              shaderCallback: (r) => const LinearGradient(
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
                colors: [
                  Colors.transparent,
                  Colors.white,
                  Colors.white,
                  Colors.transparent,
                ],
                stops: [0, .14, .80, 1],
              ).createShader(r),
              child: Image(
                image: image,
                fit: BoxFit.cover,
                excludeFromSemantics: true,
                errorBuilder: (_, _, _) => const SizedBox.shrink(),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.only(top: height - 10),
            child: ProfilePanel(
              inset: const EdgeInsets.only(top: 15, bottom: 3),
              child: child,
            ),
          ),
        ],
      );
    },
  );
}

class ProfileShortcuts extends StatelessWidget {
  const ProfileShortcuts({super.key, required this.actions});
  final List<({IconData icon, String title, VoidCallback onTap})> actions;
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 0, 10, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final action in actions)
            Expanded(
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: action.onTap,
                  borderRadius: BorderRadius.circular(20),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 47,
                          height: 47,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: Colors.white.withValues(
                                alpha: dark ? 0.22 : 0.9,
                              ),
                            ),
                            gradient: LinearGradient(
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                              colors: [
                                Colors.white.withValues(
                                  alpha: dark ? 0.20 : 0.95,
                                ),
                                Colors.white.withValues(
                                  alpha: dark ? 0.06 : 0.42,
                                ),
                              ],
                            ),
                            boxShadow: const [
                              BoxShadow(
                                color: Color(0x0d11365c),
                                blurRadius: 8,
                                offset: Offset(0, 4),
                              ),
                            ],
                          ),
                          child: Icon(
                            action.icon,
                            color: scheme.onSurface,
                            size: 24,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          action.title,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Leave equal outer margins and fit two covers before horizontal scrolling.
class ProfileShelf extends StatelessWidget {
  const ProfileShelf({
    super.key,
    this.controller,
    required this.itemCount,
    required this.itemBuilder,
    required this.decorated,
  });

  final ScrollController? controller;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final bool decorated;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 14.0;
      final width = decorated
          ? ((box.maxWidth - 3 * gap) / 2).clamp(124.0, 180.0)
          : 180.0;
      final extra = decorated
          ? (MediaQuery.textScalerOf(context).scale(14) - 14).clamp(
              0.0,
              double.infinity,
            )
          : 0.0;
      return SizedBox(
        height: 180 + extra * 3,
        child: ListView.separated(
          itemCount: itemCount,
          controller: controller,
          physics: const AlwaysScrollableScrollPhysics(),
          padding: EdgeInsets.only(
            left: decorated ? gap : 20,
            right: decorated ? gap : 20,
            top: 10,
          ),
          itemBuilder: (context, index) =>
              SizedBox(width: width, child: itemBuilder(context, index)),
          scrollDirection: Axis.horizontal,
          separatorBuilder: (_, _) => const SizedBox(width: gap),
        ),
      );
    },
  );
}
