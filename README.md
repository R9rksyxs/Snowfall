# ❄️ Snowfall

Nieve para tu Mac. Cae de forma suave sobre todo el escritorio y **se va acumulando sobre el borde superior de tus ventanas y sobre el Dock**. Minimalista, discreta y sin molestar: no intercepta clics, vive en la barra de menús y consume muy poco.

<p align="center"><img src="Resources/icon-preview.png" width="160" alt="Icono de Snowfall"></p>

## Instalación

1. Descarga `Snowfall.dmg` desde [Releases](../../releases) (o desde la pestaña *Actions → último build → Artifacts*).
2. Arrastra **Snowfall** a *Aplicaciones*.
3. Primera vez: **clic derecho sobre Snowfall → Abrir → Abrir**.
   La app no está notarizada por Apple (eso requiere una cuenta de desarrollador de pago), así que macOS pide confirmación una sola vez. Si aun así la bloquea: *Ajustes del Sistema → Privacidad y seguridad → «Abrir igualmente»*, o en Terminal:
   ```bash
   xattr -dr com.apple.quarantine /Applications/Snowfall.app
   ```
4. Aparece un copo ❄︎ en la barra de menús. Desde ahí se configura todo.

Requisitos: macOS 13 Ventura o superior (Apple Silicon e Intel).

## Qué hace

- **Dos capas de copos**: unos pequeños y nítidos «lejanos» que sí caen sobre las ventanas, y otros más grandes, borrosos y translúcidos «cercanos» que pasan por delante dando profundidad. Viento suave que cambia con el tiempo.
- **Acumulación real**: cada copo que aterriza suma a un montículo de nieve que se redondea y se afina en los extremos. Tarda un par de minutos en cubrir una ventana.
- **Respeta el orden de las ventanas**: la nieve solo se queda en la parte del borde que está a la vista; si otra ventana tapa ese tramo, ahí no se acumula.
- **Interactúa**: si arrastras una ventana con ímpetu, la nieve se sacude y cae; al cerrar una ventana, su nieve se desliza y desaparece; si la minimizas o cambias de escritorio, su nieve la espera.
- **Dock**: la nieve se posa sobre el Dock (abajo, izquierda o derecha). Con el Dock oculto no hay nada donde posarse.
- **Discreta**: se pausa sola en pantallas completas (vídeos, juegos), baja a 30 fps en modo de bajo consumo y funciona con varias pantallas.

## Menú

| Opción | Qué hace |
| --- | --- |
| Nieve activada | Pausa / reanuda |
| Intensidad | Ligera · Normal · Intensa |
| Grosor de la nieve acumulada | Fina · Normal · Profunda |
| Acumular sobre las ventanas / el Dock | Activa o desactiva cada superficie |
| Pausar en pantalla completa | Oculta la nieve en apps a pantalla completa |
| Quitar la nieve acumulada | Barre todo de golpe |
| Ajustar la nieve al Dock con precisión… | Pide permiso de *Accesibilidad* (opcional) |
| Abrir al iniciar sesión | Arranca con el Mac |

### Sobre el permiso de Accesibilidad (opcional)

Snowfall no necesita ningún permiso para funcionar: lee solo la posición y el tamaño de las ventanas (nunca su contenido ni su título). El único permiso opcional es *Accesibilidad*, que sirve para conocer con exactitud el ancho del Dock; sin él, la app lo estima a partir de la configuración del Dock, y la nieve puede quedar algo más corta o más larga que los iconos.

## Compilar desde el código

```bash
git clone <este-repo> && cd Snowfall
./scripts/build_dmg.sh        # genera build/Snowfall.app y build/Snowfall.dmg
# o solo para probar:
swift run -c release
```

Cada `push` a `main` compila automáticamente en GitHub Actions y deja el `.dmg` como artefacto. Además, cada `push` publica (o actualiza) la *Release* `v1.0.0` con el `.dmg` adjunto; para una versión nueva, sube una etiqueta `v*` (p. ej. `v1.1.0`).

## Cómo está hecho

- `Sources/Snowfall/SnowScene.swift`: escena SpriteKit con la física de copos, los mapas de altura de nieve y los «escombros» que caen.
- `Sources/Snowfall/WindowScanner.swift`: lectura de ventanas con `CGWindowListCopyWindowInfo` y localización del Dock.
- `Sources/Snowfall/SnowController.swift`: una ventana transparente que no captura el ratón por pantalla y el bucle de escaneo (5 Hz en reposo, 30 Hz mientras se arrastra una ventana).
- `Sources/Snowfall/AppDelegate.swift`: icono y menú de la barra de menús.

## Licencia

MIT
