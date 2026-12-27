import 'package:flame/components.dart';
import 'package:flame/flame.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';

class SkyComponent extends SpriteComponent {
  Future<Sprite?> _loadBackground() async {
    // Cargamos el archivo directamente del bundle en lugar de usar
    // Sprite.load/Flame.images: el caché de Flame conserva el Future fallido y
    // además genera una excepción asíncrona no manejada cuando la carga falla.
    try {
      final data = await rootBundle.load('assets/images/background.jpg');
      final image = await decodeImageFromList(Uint8List.sublistView(data));
      Flame.images.add('background.jpg', image);
      return Sprite(image);
    } catch (error) {
      if (kDebugMode) {
        debugPrint('No se pudo cargar background.jpg: $error');
      }
      return null;
    }
  }

  @override
  Future<void> onLoad() async {
    position = Vector2.all(0);
    sprite = await _loadBackground();
    size = sprite?.originalSize ?? Vector2.zero();
    return super.onLoad();
  }
}
