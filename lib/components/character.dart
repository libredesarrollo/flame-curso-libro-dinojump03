import 'package:flame/collisions.dart';
import 'package:flame/components.dart';

enum MovementType {
  walkingright,
  walkingleft,
  runright,
  runleft,
  idle,
  jump,
  fall,
  jumpright,
  jumpleft,
}

class Character extends SpriteAnimationComponent
    with KeyboardHandler, CollisionCallbacks {
  /// Constantes de física en píxeles por segundo (independientes del framerate).
  /// Equivalen al comportamiento anterior a 60 Hz: 15 px/frame => 900 px/s².
  static const double gravity = 900.0;
  static const double jumpSpeed = 600.0;
  static const double walkSpeed = 600.0;
  static const double runSpeed = 1200.0;
  static const double terminalVelocity = 150.0;

  /// Tasas de cambio de la velocidad horizontal (px/s²): definen qué tan
  /// rápido arranca y frena el jugador en lugar de cambiar de golpe.
  static const double groundAcceleration = 3600.0;
  static const double groundFriction = 4800.0;
  static const double airAcceleration = 1800.0;
  static const double airDrag = 300.0;

  /// Coyote time: margen tras dejar el borde (o entre dos bloques contiguos
  /// del mapa) en el que todavía se puede saltar.
  static const double coyoteTime = 0.12;
  /// Jump buffer: si pulsas salto justo antes de aterrizar, se ejecuta al
  /// volver a tocar suelo.
  static const double jumpBufferTime = 0.12;
  /// Salto variable: al soltar la tecla mientras todavía sube más rápido que
  /// esta velocidad, se recorta la velocidad vertical en este factor.
  static const double variableJumpCutVelocity = -240.0;
  static const double variableJumpCutMultiplier = 0.45;

  /// Limita el paso de integración para evitar atravesar plataformas si un
  /// frame tarda demasiado (por ejemplo, al volver de otra ventana).
  static const double maxPhysicsStep = 1.0 / 30.0;

  int animationIndex = 0;

  MovementType movementType = MovementType.idle;

  Vector2 velocity = Vector2(0, 0);

  final double spriteSheetWidth = 680;
  final double spriteSheetHeight = 472;

  bool inGround = false;
  bool jumpUp = false;
  bool right = true;
  bool collisionXRight = false;
  bool collisionXLeft = false;

  late SpriteAnimation deadAnimation;
  late SpriteAnimation idleAnimation;
  late SpriteAnimation jumpAnimation;
  late SpriteAnimation runAnimation;
  late SpriteAnimation walkAnimation;
  late SpriteAnimation walkSlowAnimation;

  late RectangleHitbox body /*, foot*/;
}
