import 'package:flame/components.dart';
import 'package:flame/experimental.dart';
import 'package:flame/game.dart';
import 'package:flame/input.dart';

import 'package:dinojump03/components/meteor_component.dart';
import 'package:dinojump03/components/player_component.dart';
import 'package:dinojump03/components/sky_component.dart';
import 'package:dinojump03/components/tile_map_component.dart';
import 'package:dinojump03/ovelays/game_over.dart';
import 'package:dinojump03/ovelays/stadistics.dart';
import 'package:dinojump03/utils/sound_manager.dart';

// import 'package:audioplayers/audioplayers.dart';
import 'package:material_ui/material_ui.dart';

class MyGame extends FlameGame
    with HasKeyboardHandlerComponents, HasCollisionDetection {
  double elapsedTime = 0.0;
  int collisionMeteors = 0;
  PlayerComponent? _player;

  /// El jugador se crea cuando termina de cargar el mapa; los overlays lo usan
  /// a través de este getter una vez montado.
  PlayerComponent get player => _player!;
  late TileMapComponent background;

  final world = World();
  final sound = SoundManager();

  late final CameraComponent cameraComponent;

  @override
  Future<void> onLoad() async {
    background = TileMapComponent();
    add(world);

    world.add(SkyComponent());
    world.add(background);

    background.loaded.then(
      (value) {
        final newPlayer =
            PlayerComponent(mapSize: background.tiledMap.size, game: this);
        _player = newPlayer;
        //add(newPlayer);

        cameraComponent = CameraComponent(world: world);
        cameraComponent.follow(newPlayer);
        cameraComponent.setBounds(Rectangle.fromLTRB(
            0, 0, background.tiledMap.size.x, background.tiledMap.size.y));
        // cameraComponent.viewfinder.anchor = Anchor.bottomLeft;
        cameraComponent.viewfinder.anchor = const Anchor(0.4, 0.4);
        add(cameraComponent);

        world.add(newPlayer);

        // camera.followComponent(player,
        //     worldBounds: Rect.fromLTRB(
        //         0, 0, background.tiledMap.size.x, background.tiledMap.size.y));
      },
    );

    await startBgMusic();
    add(ScreenHitbox());
  }

  @override
  void update(double dt) {
    if (elapsedTime > 1.0) {
      Vector2 cp = cameraComponent.viewfinder.position;

      cp.y = cameraComponent.viewfinder.position.y -
          cameraComponent.viewport.size.y;
      world.add(MeteorComponent(cameraPosition: cp));
      elapsedTime = 0.0;
    }
    elapsedTime += dt;
    super.update(dt);
  }

  @override
  Color backgroundColor() {
    super.backgroundColor();
    return Colors.purple;
  }

  void addConsumibles() {
    background.addConsumibles();
  }

  /// Si la ventana pierde el foco o la app pasa a segundo plano, es posible
  /// que el sistema no entregue el KeyUpEvent; liberamos las teclas para que
  /// el dino no siga caminando al volver.
  void releasePlayerKeys() {
    _player?.releaseKeys();
  }

  @override
  void lifecycleStateChange(AppLifecycleState state) {
    super.lifecycleStateChange(state);
    if (state != AppLifecycleState.resumed) {
      releasePlayerKeys();
    }
  }

  @override
  void onRemove() {
    sound.stopBgm();
    super.onRemove();
  }

  Future<void> startBgMusic() {
    return sound.playBgm('background.wav', volume: 0.1);
  }
}

void main() {
  final focusNode = FocusNode();
  final game = MyGame();
  focusNode.addListener(() {
    if (!focusNode.hasFocus) {
      game.releasePlayerKeys();
    }
  });

  runApp(GameWidget(
    game: game,
    focusNode: focusNode,
    overlayBuilderMap: {
      'Statistics': (context, MyGame game) {
        return Statistics(
          game: game,
        );
      },
      'GameOver': (context, MyGame game) {
        return GameOver(
          game: game,
        );
      }
    },
    initialActiveOverlays: const ['Statistics'],
  ));
}
