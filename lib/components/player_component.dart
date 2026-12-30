import 'package:dinojump03/components/ground.dart';
import 'package:dinojump03/components/meteor_component.dart';
import 'package:dinojump03/components/character.dart';
import 'package:dinojump03/utils/create_animation_by_limit.dart';
import 'package:dinojump03/consumibles/life.dart';
import 'package:dinojump03/consumibles/shield.dart';
import 'package:dinojump03/consumibles/win.dart';
import 'package:dinojump03/main.dart';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'package:flame/collisions.dart';
import 'package:flame/sprite.dart';
import 'package:flame/flame.dart';
import 'package:flame/components.dart';

import 'package:flame_audio/flame_audio.dart';

class PlayerComponent extends Character {
  Vector2 mapSize;
  MyGame game;

  bool blockPlayer = false;
  double blockPlayerTime = 2.0;
  double blockPlayerElapseTime = 0;

  bool inviciblePlayer = false;
  double inviciblePlayerTime = 8.0;
  double inviciblePlayerElapseTime = 0;

  late SpriteAnimationTicker deadAnimationTicker;

  AudioPlayer? audioPlayerRunning;

  /// Solo las teclas de movimiento se guardan; un atajo o modificador ajeno
  /// no debe mantener al dino caminando.
  static final Set<LogicalKeyboardKey> _movementKeys = {
    LogicalKeyboardKey.arrowRight,
    LogicalKeyboardKey.keyD,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.keyA,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.keyW,
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
  };

  /// Estado del teclado por frame: onKeyEvent solo atiende acciones puntuales
  /// y update(dt) es la única fuente de verdad para el movimiento.
  final Set<LogicalKeyboardKey> _keysPressed = {};

  final Set<Ground> _groundContacts = {};
  /// Suelos sobre los que los pies se apoyan desde arriba (no choques laterales).
  final Set<Ground> _supportedGrounds = {};
  double _previousFeetY = 0;

  /// Tiempo de gracia durante el despegue para que un contacto residual del
  /// suelo no re-enganche al jugador en el mismo frame.
  static const double _jumpGroundLockTime = 0.05;
  /// Margen de suelo tras perder el contacto: puentea los huecos de un frame
  /// entre bloques contiguos sin cambiar de animación ni de aceleración.
  static const double _groundGraceTime = 0.07;
  double _groundContactLockTimer = 0;
  double _groundGraceTimer = 0;
  double _coyoteTimer = 0;
  double _jumpBufferTimer = 0;

  /// Sincroniza las teclas con el estado real de HardwareKeyboard: descarta
  /// teclas ajenas y teclas cuyo KeyUpEvent no haya llegado al componente.
  void _syncKeys() {
    final liveKeys = HardwareKeyboard.instance.logicalKeysPressed;
    _keysPressed
      ..clear()
      ..addAll(liveKeys.where(_movementKeys.contains));
  }

  static bool _isJumpKey(LogicalKeyboardKey key) {
    return key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.keyW;
  }

  /// +1 derecha, -1 izquierda, 0 si no hay tecla o si ambas están pulsadas.
  double _horizontalDirection() {
    final left = _keysPressed.contains(LogicalKeyboardKey.arrowLeft) ||
        _keysPressed.contains(LogicalKeyboardKey.keyA);
    final right = _keysPressed.contains(LogicalKeyboardKey.arrowRight) ||
        _keysPressed.contains(LogicalKeyboardKey.keyD);
    if (left == right) return 0;
    return right ? 1 : -1;
  }

  bool get _isRunning => _keysPressed.contains(LogicalKeyboardKey.shiftLeft) ||
      _keysPressed.contains(LogicalKeyboardKey.shiftRight);

  /// Mueve [current] hacia [target] sin pasarse, limitando el cambio a
  /// [maxDelta] (tasa * dt), base de la aceleración y el frenado suaves.
  static double _moveTowards(double current, double target, double maxDelta) {
    final delta = target - current;
    if (delta.abs() <= maxDelta) return target;
    return current + delta.sign * maxDelta;
  }

  /// Libera el movimiento (por ejemplo al perder el foco de la ventana o al
  /// reiniciar) para que el personaje no quede caminando solo.
  void releaseKeys() {
    _keysPressed.clear();
    _jumpBufferTimer = 0;
    _coyoteTimer = 0;
    _groundContactLockTimer = 0;
    _groundGraceTimer = 0;
    velocity.x = 0;
    _setMode(MovementType.idle);
    if (audioPlayerRunning?.state == PlayerState.playing) {
      audioPlayerRunning?.stop();
    }
  }

  PlayerComponent({required this.mapSize, required this.game}) : super() {
    anchor = Anchor.center;
    // anchor = Anchor.bottomLeft;
    debugMode = true;
    // scale = Vector2.all(.5);
  }

  int count = 0;

  @override
  Future<void>? onLoad() async {
    final spriteImage = await Flame.images.load('dinofull.png');
    final spriteSheet = SpriteSheet(
        image: spriteImage,
        srcSize: Vector2(spriteSheetWidth, spriteSheetHeight));

    // init animation
    deadAnimation = spriteSheet.createAnimationByLimit(
        xInit: 0, yInit: 0, step: 8, sizeX: 5, stepTime: .08, loop: false);
    idleAnimation = spriteSheet.createAnimationByLimit(
        xInit: 1, yInit: 2, step: 10, sizeX: 5, stepTime: .08);
    jumpAnimation = spriteSheet.createAnimationByLimit(
        xInit: 3, yInit: 0, step: 12, sizeX: 5, stepTime: .08, loop: false);
    runAnimation = spriteSheet.createAnimationByLimit(
        xInit: 5, yInit: 0, step: 8, sizeX: 5, stepTime: .08);
    walkAnimation = spriteSheet.createAnimationByLimit(
        xInit: 6, yInit: 2, step: 10, sizeX: 5, stepTime: .08);
    walkSlowAnimation = spriteSheet.createAnimationByLimit(
        xInit: 6, yInit: 2, step: 10, sizeX: 5, stepTime: .32);
    // end animation

    deadAnimationTicker = deadAnimation.createTicker();

    reset();

    body = RectangleHitbox(
        size: Vector2(spriteSheetWidth / 4 - 70, spriteSheetHeight / 4 - 20),
        position: Vector2(25, 10))
      ..collisionType = CollisionType.active
      ..debugMode = true
      ..debugColor = Colors.orange;

    audioPlayerRunning = await game.sound.loopSfx('step.wav');
    await audioPlayerRunning?.stop();

    // foot = RectangleHitbox(
    //     size: Vector2(50, 10),
    //     position: Vector2(55, spriteSheetHeight / 4 - 20))
    //   ..collisionType = CollisionType.passive;

    add(body);
    // add(foot);

    return super.onLoad();
  }

  @override
  bool onKeyEvent(KeyEvent event, Set<LogicalKeyboardKey> keysPressed) {
    if (blockPlayer) {
      return true;
    }

    _syncKeys();

    // Solo acciones puntuales: KeyDownEvent no incluye el auto-repeat del SO
    // (ésas llegan como KeyRepeatEvent), así que mantener la tecla no dispara
    // saltos repetidos.
    if (event is KeyDownEvent && _isJumpKey(event.logicalKey)) {
      _jumpBufferTimer = Character.jumpBufferTime;
    }

    // Salto variable: al soltar en ascenso recortamos parte de la velocidad.
    if (event is KeyUpEvent && _isJumpKey(event.logicalKey)) {
      if (velocity.y < Character.variableJumpCutVelocity) {
        velocity.y *= Character.variableJumpCutMultiplier;
      }
    }

    return true;
  }

  /// Único punto de salto (suelo o coyote time).
  void _executeJump() {
    velocity.y = -Character.jumpSpeed;
    _jumpBufferTimer = 0;
    _coyoteTimer = 0;
    _groundGraceTimer = 0;
    _groundContactLockTimer = _jumpGroundLockTime;
    inGround = false;
    jumpUp = true;
  }

  /// Velocidad horizontal suave: acelera y frena con _moveTowards en lugar de
  /// asignar valores fijos por evento. En el aire conserva la inercia.
  void _updateHorizontalVelocity(double dt) {
    final dir = _horizontalDirection();
    final vx = velocity.x;
    final blockedRight = collisionXRight || position.x >= mapSize.x;
    final blockedLeft = collisionXLeft || position.x <= 0;

    if ((dir > 0 && blockedRight) || (dir < 0 && blockedLeft)) {
      velocity.x = _moveTowards(vx, 0, Character.groundFriction * dt);
      return;
    }

    if (inGround) {
      final targetVx =
          dir * (_isRunning ? Character.runSpeed : Character.walkSpeed);
      final rate =
          dir != 0 ? Character.groundAcceleration : Character.groundFriction;
      velocity.x = _moveTowards(vx, targetVx, rate * dt);
    } else if (dir != 0) {
      // En el aire Shift no acelera: solo girar o acelerar hasta walkSpeed;
      // si ya venimos más rápido en el mismo sentido, conservamos el impulso.
      final targetVx = dir * Character.walkSpeed;
      if (dir * vx < 0 || vx.abs() < targetVx.abs()) {
        velocity.x = _moveTowards(vx, targetVx, Character.airAcceleration * dt);
      }
    } else {
      // Sin tecla en el aire: rozamiento muy leve para no cortar la inercia.
      velocity.x = _moveTowards(vx, 0, Character.airDrag * dt);
    }
  }

  /// Elige el estado y el facing a partir de la velocidad real y el contacto,
  /// y ajusta la cadencia de la animación a la velocidad.
  void _updateAnimation() {
    final dir = _horizontalDirection();
    final vx = velocity.x;
    final vy = velocity.y;
    final speedX = vx.abs();

    final facingDir = dir != 0 ? dir : (speedX > 1 ? vx.sign : 0);
    if (facingDir != 0) {
      setFacing(facingDir > 0);
    }

    MovementType next;
    if (!inGround) {
      next = vy < 0 ? MovementType.jump : MovementType.fall;
    } else if (speedX > Character.walkSpeed * 1.25) {
      next = facingDir >= 0 ? MovementType.runright : MovementType.runleft;
    } else if (speedX > 1) {
      next =
          facingDir >= 0 ? MovementType.walkingright : MovementType.walkingleft;
    } else {
      next = MovementType.idle;
    }

    if (next != movementType) {
      _setMode(next);
    }

    // Flame 1.38 no expone `speed` en SpriteAnimation, pero sí `stepTime`.
    if (animation == walkAnimation || animation == runAnimation) {
      final base =
          animation == runAnimation ? Character.runSpeed : Character.walkSpeed;
      final factor = (speedX / base).clamp(0.35, 1.6);
      animation!.stepTime = 0.08 / factor;
    }

    if (movementType == MovementType.idle || !inGround) {
      if (audioPlayerRunning?.state == PlayerState.playing) {
        audioPlayerRunning?.stop();
      }
    } else if (audioPlayerRunning?.state == PlayerState.stopped) {
      audioPlayerRunning?.resume();
    }
  }

  /// Voltea el sprite solo cuando el sentido cambia de verdad.
  void setFacing(bool faceRight) {
    if (faceRight == right) return;
    flipHorizontally();
    right = faceRight;
  }

  void _setMode(MovementType mode) {
    movementType = mode;
    switch (mode) {
      case MovementType.idle:
        animation = idleAnimation;
        break;
      case MovementType.walkingleft:
      case MovementType.runleft:
        setFacing(false);
        animation =
            mode == MovementType.walkingleft ? walkAnimation : runAnimation;
        break;
      case MovementType.walkingright:
      case MovementType.runright:
        setFacing(true);
        animation =
            mode == MovementType.walkingright ? walkAnimation : runAnimation;
        break;
      case MovementType.jump:
      case MovementType.fall:
      case MovementType.jumpright:
      case MovementType.jumpleft:
        animation = jumpAnimation;
        break;
    }
  }

  @override
  void update(double dt) {
    _syncKeys();

    if (blockPlayer) {
      if (blockPlayerElapseTime > blockPlayerTime) {
        blockPlayer = false;
        blockPlayerElapseTime = 0.0;
      }
      blockPlayerElapseTime += dt;
    } else {
      if (_groundContactLockTimer > 0) {
        _groundContactLockTimer =
            (_groundContactLockTimer - dt).clamp(0.0, _jumpGroundLockTime);
      }
      if (_jumpBufferTimer > 0) {
        _jumpBufferTimer =
            (_jumpBufferTimer - dt).clamp(0.0, Character.jumpBufferTime);
      }

      // El contacto real se complementa con un margen breve y con coyote time
      // para puentear el hueco de un frame entre dos bloques de suelo contiguos.
      if (_supportedGrounds.isNotEmpty && _groundContactLockTimer <= 0) {
        _groundGraceTimer = _groundGraceTime;
      } else {
        _groundGraceTimer =
            (_groundGraceTimer - dt).clamp(0.0, _groundGraceTime);
      }
      inGround = _groundGraceTimer > 0 && _groundContactLockTimer <= 0;
      if (inGround) {
        _coyoteTimer = Character.coyoteTime;
      } else {
        _coyoteTimer = (_coyoteTimer - dt).clamp(0.0, Character.coyoteTime);
      }

      if (_jumpBufferTimer > 0 && (inGround || _coyoteTimer > 0)) {
        _executeJump();
      }

      _updateHorizontalVelocity(dt);
    }

    if (inviciblePlayer) {
      if (inviciblePlayerElapseTime > inviciblePlayerTime) {
        inviciblePlayer = false;
        inviciblePlayerElapseTime = 0.0;
      }
      inviciblePlayerElapseTime += dt;
    }

    // Posición de los pies antes de integrar: permite distinguir un aterrizaje
    // desde arriba de un choque lateral con una plataforma.
    _previousFeetY = body.absolutePosition.y + body.size.y;

    // Los temporizadores usan el dt real; la física limita el paso para evitar
    // desplazamientos excesivos tras un frame largo.
    final physicsDt = dt.clamp(0.0, Character.maxPhysicsStep);

    if (!inGround) {
      // en el aire
      if (velocity.y > 0 && jumpUp) {
        jumpUp = false;
      }

      velocity.y = (velocity.y + Character.gravity * physicsDt).clamp(
        -Character.jumpSpeed,
        Character.terminalVelocity,
      );
    } else {
      velocity.y = 0;
    }

    position += velocity * physicsDt;

    // Mientras el jugador está bloqueado (p. ej. animación de muerte) no se
    // debe sobrescribir la animación desde la velocidad.
    if (!blockPlayer) {
      _updateAnimation();
    }
    deadAnimationTicker.update(dt);

    super.update(dt);
  }

  /// Apoya los pies del jugador sobre la superficie del suelo cuando viene
  /// desde arriba, sin depender del número de puntos de intersección.
  void _resolveGroundContact(Ground ground) {
    if (jumpUp || velocity.y < 0 || _groundContactLockTimer > 0) {
      return;
    }

    // Un solape mínimo de 0.5 px evita que los bordes exactos dejen de
    // colisionar y provoquen micro-botes al caminar.
    const groundOverlap = 0.5;
    final groundTop = ground.absolutePosition.y;
    final feetY = body.absolutePosition.y + body.size.y;
    if (_previousFeetY > groundTop + 2 ||
        feetY <= groundTop + groundOverlap) {
      return;
    }

    position.y -= feetY - groundTop - groundOverlap;
    velocity.y = 0;
    jumpUp = false;
    _supportedGrounds.add(ground);
  }

  @override
  void onCollisionStart(Set<Vector2> intersectionPoints, PositionComponent other) {
    if (other is ScreenHitbox) {
      if (intersectionPoints.first[0] <= 0.0) {
        // left
        collisionXLeft = true;
      } else if (intersectionPoints.first[0] >= mapSize.x) {
        // right
        collisionXRight = true;
      }
    }

    if (other is Ground) {
      _groundContacts.add(other);
      _resolveGroundContact(other);
    }

    if (other is Life && game.collisionMeteors > 0) {
      game.sound.playSfx('explosion.wav');
      game.collisionMeteors--;
      game.overlays.remove('Statistics');
      game.overlays.add('Statistics');
      other.removeFromParent();
    }

    if (other is Shield) {
      inviciblePlayer = true;
      other.removeFromParent();
    }

    if (other is Win) {
      game.paused = true;
      game.overlays.add('GameOver');
    }

    if (game.collisionMeteors >= 3 && !inviciblePlayer) {
      reset(dead: true);
      game.sound.playSfx('die.mp3');
    }

    super.onCollisionStart(intersectionPoints, other);
  }

  @override
  void onCollision(Set<Vector2> intersectionPoints, PositionComponent other) {
    if (other is Ground) {
      _resolveGroundContact(other);
    }
    super.onCollision(intersectionPoints, other);
  }

  @override
  void onCollisionEnd(PositionComponent other) {
    if (other is ScreenHitbox) {
      collisionXLeft = collisionXRight = false;
    }

    if (other is Ground) {
      _groundContacts.remove(other);
      _supportedGrounds.remove(other);
    }

    if (other is MeteorComponent && !inviciblePlayer /*&& body.isColliding*/) {
      game.collisionMeteors++;
      game.overlays.remove('Statistics');
      game.overlays.add('Statistics');
    }

    super.onCollisionEnd(other);
  }

  void reset({bool dead = false}) async {
    game.overlays.remove('Statistics');
    game.overlays.add('Statistics');
    releaseKeys();
    velocity = Vector2.all(0);
    _groundContacts.clear();
    _supportedGrounds.clear();
    _previousFeetY = 0;
    inGround = false;
    jumpUp = false;
    game.paused = false;
    blockPlayer = true;
    inviciblePlayer = true;
    if (dead) {
      animation = deadAnimation;

      deadAnimationTicker = deadAnimation.createTicker();
      deadAnimationTicker.onFrame = (index) {
        // print("-----" + index.toString());
        if (deadAnimationTicker.isLastFrame) {
          animation = idleAnimation;
          position =
              Vector2(spriteSheetWidth / 4, mapSize.y - spriteSheetHeight);
        }
      };

      deadAnimationTicker.onComplete = () {
        if (animation == deadAnimation) {
          animation = idleAnimation;
          position =
              Vector2(spriteSheetWidth / 4, mapSize.y - spriteSheetHeight);
        }
      };
    } else {
      animation = idleAnimation;
      position = Vector2(spriteSheetWidth / 4, mapSize.y - spriteSheetHeight);
      size = Vector2(spriteSheetWidth / 4, spriteSheetHeight / 4);
    }
    game.collisionMeteors = 0;
    game.addConsumibles();

    //position = Vector2(spriteSheetWidth / 4, 0);
  }
}
