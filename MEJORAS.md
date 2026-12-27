# Plan de mejoras — dinojump03

Documento de trabajo con los problemas detectados y las mejoras propuestas para el juego (Flutter + Flame).
Ordenado por prioridad: **correcciones funcionales → jugabilidad/UX → calidad y rendimiento**.

---

## Estado actual

Runner 2D con Flame: un dinosaurio se desplaza y salta sobre un mapa Tiled (`assets/tiles/map3.tmx`),
esquiva meteoros que caen desde arriba y recoge tres consumibles: `Life` (steak, recupera una vida),
`Shield` (invencibilidad temporal) y `Win` (meta). Cámara con `CameraComponent` siguiendo al jugador,
HUD en Flutter como overlay (`Statistics`) y pantalla de fin (`GameOver`).

---

## Fase 1 — Correcciones funcionales (P0)

### 1.1 Física independiente del framerate
- **Archivo:** `lib/components/player_component.dart:249-263`
- **Problema:** `velocity.y += gravity` no multiplica por `dt`. A 120 Hz el jugador cae el doble de rápido que a 60 Hz.
  Además `gravity = 15` y `terminalVelocity = 150` (`lib/components/character.dart:21`,
  `lib/components/player_component.dart:32`) están mezclados con `jumpForceUp = 600` usado también
  como velocidad horizontal de caminata (`:168-169`), dificultando el balanceo.
- **Cambio propuesto:**
  - Pasar gravedad, velocidades y salts a unidades/segundo y aplicar `velocity.y += gravity * dt`.
  - Separar constantes: `gravity`, `jumpSpeed`, `walkSpeed`, `runSpeed`, `terminalVelocity`.
  - Ajustar tamaño del hitbox y comprobar que el salto no atraviesa plataformas a baja tasa de frames.

### 1.2 Daño registrado en `onCollisionEnd` y muerte en colisiones de ítems
- **Archivo:** `lib/components/player_component.dart:317-338, 354-358`
- **Problema:**
  - `game.collisionMeteors++` ocurre en `onCollisionEnd` (`:354`), al *abandonar* la colisión, no al impactar.
  - `if (game.collisionMeteors >= 3 && !inviciblePlayer)` (`:335`) se evalúa en **cualquier**
    `onCollisionStart`, incluidos `Life`, `Shield` y `Win`: puedes morir al recoger un ítem.
- **Cambio propuesto:**
  - Mover el daño a `onCollisionStart` cuando `other is MeteorComponent` y `!invinciblePlayer`.
  - Añadir un pequeño *cooldown* de invulnerabilidad tras el golpe para no contar varios meteoros en el mismo frame.
  - Evaluar la muerte **solo** cuando el estado de vida llega a 0, fuera de las ramas de consumibles.
  - Unificar la gestión de vidas en el estado del juego (`health`, `maxHealth = 3`).

### 1.3 Detección de suelo frágil
- **Archivo:** `lib/components/player_component.dart:284-315`
- **Problema:** exige `points.length == 2`, usa un `print(v.toString())` en cada colisión y calcula
  `separationDistance` con números mágicos (`size.y / 2 - collisionNormal.length - 10`).
- **Cambio propuesto:**
  - Usar un hitbox de pies o resolver la colisión contra `Ground` de forma estable sin depender del
    número de puntos de intersección (comprobar normal + `velocity.y >= 0` y alinear `position.y`).
  - Eliminar el `print`.

### 1.4 `reset()` incompleto
- **Archivo:** `lib/components/player_component.dart:363-400`
- **Problema:** no reinicia `inGround`, `jumpUp`, `blockPlayerElapseTime` ni `inviciblePlayerElapseTime`;
  no elimina los meteoros presentes en pantalla (pueden matar al reaparecer); no detiene el audio de pasos;
  `deadAnimationTicker` se actualiza manualmente en `update()` y a la vez mediante `animation = deadAnimation`.
- **Cambio propuesto:**
  - Extraer `resetState()` que restaure **todo** el estado del jugador y del juego.
  - Limpiar los `MeteorComponent` del `world` al reiniciar.
  - Dejar que el `SpriteAnimationComponent` gestione el ticker de la animación de muerte (sin `update` manual).

### 1.5 Inicialización de cámara y spawn de meteoros
- **Archivo:** `lib/main.dart:28-73`
- **Problema:**
  - `onLoad()` crea la cámara dentro de `background.loaded.then(...)`, pero `update()` accede a
    `cameraComponent` desde el primer frame → posible `LateInitializationError`.
  - `elapsedTime > 1.0` y `cameraComponent.viewfinder.position.y - viewport.size.y` no tienen en cuenta
    el `anchor = const Anchor(0.4, 0.4)` ni el zoom, por lo que los meteoros pueden aparecer dentro de la vista.
- **Cambio propuesto:**
  - Usar `await` en `onLoad()` en lugar de `.then()`, y crear la cámara antes de iniciar el bucle de spawn.
  - Calcular el rectángulo visible en coordenadas del mundo con
    `cameraComponent.viewfinder.visibleWorldRect` para posicionar los meteoros justo por encima.
  - Definir `spawnInterval` como constante y hacerlo configurable por dificultad.

### 1.6 HUD sin rebuilds forzados
- **Archivos:** `lib/ovelays/stadistics.dart`, `lib/components/player_component.dart:320-321, 356-357`
- **Problema:** cada cambio de vidas elimina y vuelve a añadir el overlay `'Statistics'` para forzar el repintado.
- **Cambio propuesto:**
  - Crear una clase `GameState` (o `ValueNotifier`s en `MyGame`) con `health`, `score`, `invincibleRemaining`,
    `paused`, `status` (`menu`, `playing`, `paused`, `dead`, `won`).
  - El overlay escucha con `ValueListenableBuilder` y se actualiza solo, sin tocar `overlays`.

### 1.7 Manejo seguro de errores de audio ✅ (aplicado)
- **Archivos:** `lib/utils/sound_manager.dart` (nuevo), `lib/main.dart`, `lib/components/player_component.dart`
- **Problema:** al ejecutar en Linux sin los plugins de GStreamer, `FlameAudio.bgm.play('background.wav')`
  lanzaba `AudioPlayers Exception: AudioPlayerException(... PlatformException(LinuxAudioError, ...))`.
  `startBgMusic()` no hacía `await` ni `try/catch`, por lo que el error quedaba sin manejar.
- **Solución aplicada:**
  - `SoundManager` centraliza `initialize()`, `playBgm()`, `loopSfx()`, `playSfx()`, `stopBgm()` y
    `setEnabled()` con `try/catch`; si el audio falla, desactiva el sonido y el juego continúa.
  - En Linux se ajusta `AudioLogger.logLevel = AudioLogLevel.none` para silenciar los errores que
    `audioplayers` imprime por el *event stream* (que un `try/catch` por sí solo no suprime).
  - `audioPlayerRunning` pasa a ser nullable (`AudioPlayer?`) para tolerar que `step.wav` no cargue.
  - Documento de apoyo para el libro: `docs/capturar_error_audio_linux.html`.
- **Causa raíz en el entorno:** instalar `gstreamer1.0-plugins-good`, `gstreamer1.0-plugins-base`
  (y `gstreamer1.0-libav` / `gstreamer1.0-plugins-ugly` según el formato) habilita el audio en Linux.

### 1.8 Carga tolerante de imágenes ✅ (aplicado)
- **Archivo:** `lib/components/sky_component.dart`
- **Problema:** `Sprite.load()` usa `Flame.images`, que cachea el `Future` de cada imagen y además
  encadena un `.then()` sin manejador de error: cuando el bundle nativo devuelve datos vacíos
  (p. ej. un *hot restart* sobre un binario de Linux antiguo), el error
  `Unable to load asset: "assets/images/background.jpg"` se repite y se reporta como
  excepción no manejada aunque se atrape con `try/catch`.
- **Solución aplicada:** cargar `assets/images/background.jpg` directamente con
  `rootBundle.load()` + `decodeImageFromList()` (usando `Uint8List.sublistView` para respetar
  el offset del `ByteData`), registrar la imagen en `Flame.images.add()` y devolver `null`
  con un `debugPrint` si falla, para que el juego continúe con el color de fondo.
- **Nota:** el *hot restart* no recrea el proceso nativo ni su gestor de assets; tras cambios
  de assets o del bundle hay que **detener y volver a ejecutar** la app por completo.

---

## Fase 2 — Jugabilidad y experiencia (P1)

- [ ] **Controles táctiles y gamepad:** hoy solo teclado (`HasKeyboardHandlerComponents`).
  Añadir botones en pantalla (izquierda/derecha/salto/correr) o joystick virtual, y soporte de
  `GamepadDetector` para móvil, web y desktop.
- [ ] **Flujo de pantallas:** menú de inicio con instrucciones, pausa con opciones
  (reanudar / reiniciar / silenciar) y pantalla de **victoria** diferenciada. Actualmente `Win`
  pausa el juego y muestra `GameOver` (`player_component.dart:330-333`), lo que confunde al jugador.
- [ ] **Puntuación y progresión:** distancia recorrida, meteoros esquivados, tiempo y récord persistido
  con `shared_preferences`. Dificultad progresiva: incrementar frecuencia y velocidad de meteoros
  según la puntuación (ahora es fijo: 1 meteoro/s a 500 px/s).
- [ ] **Feedback de impacto y recogida:** partículas (`ParticleSystem` de Flame) al aterrizar,
  saltar, destruir un meteorito y recoger consumibles; sacudida de cámara al recibir daño;
  parpadeo/aura visible mientras `invinciblePlayer` está activo.
- [ ] **Audio completo:** reproducir `assets/audio/jump.wav` (actualmente sin uso) al saltar,
  `explosion.wav` al chocar con un meteorito y `die.mp3` al morir; control de mute/volumen en el HUD.
- [ ] **Ciclo de vida de meteoros:** limpiarlos en `reset()`, ajustar `CircleHitbox` al sprite
  (`lib/components/meteor_component.dart:29, 48`) y evitar acumulaciones fuera de pantalla.

---

## Fase 3 — Calidad, arquitectura y rendimiento (P2)

- [ ] **Hitboxes de depuración condicionales:** `debugMode = true` está fijo en `player_component.dart:42, 78`,
  `ground.dart:7`, `meteor_component.dart:16`, `life.dart:6`, `shield.dart:6`, `win.dart:6`.
  Envolver en `if (kDebugMode)` para no mostrarlos en release.
- [ ] **Optimización de assets:**
  - `assets/audio/background.wav` ≈ 9,8 MB sin comprimir → convertir a `.mp3`/`.ogg`.
  - `assets/images/dinofull.png` ≈ 5,3 MB → comprimir (pngquant/oxipng o WebP) o recortar sprite sheet.
  - Retirar `map.tmx`, `map2.tmx`, `tile.tsx` y `_meteor.png` si no se usan, y revisar la
    dependencia `material_ui` (`pubspec.yaml:42`), aparentemente sin uso.
- [ ] **Limpieza de nombres y código:** renombrar `lib/ovelays/` → `lib/overlays/`,
  `stadistics.dart` → `statistics.dart`, `inviciblePlayer` → `invinciblePlayer`;
  extraer constantes de física y balanceo a `lib/config/game_config.dart`; eliminar código comentado.
- [ ] **Análisis y pruebas:** dejar `flutter analyze` sin avisos y añadir `test/` con pruebas de
  estado de vidas/colisiones y del HUD.
- [ ] **Responsive y accesibilidad:** adaptar cámara/overlay a distintos tamaños de pantalla
  (textos y botones fijos de 30/40 en `stadistics.dart`), respetar `SafeArea` y ofrecer escala de UI.

---

## Orden de ejecución sugerido

1. **Fase 1 completa** — el juego deja de tener comportamientos incorrectos y el estado pasa a un único dueño.
2. **Fase 2** — controles móviles, pantallas y puntuación/progresión.
3. **Fase 3** — pulido visual/sonoro, reducción de tamaño y tests.

Cada fase se puede validar ejecutando `flutter analyze` y probando en web + Android/iOS;
los cambios de Fase 1 conviene hacerlos con `debugMode` activado para verificar colisiones antes de desactivarlo.
