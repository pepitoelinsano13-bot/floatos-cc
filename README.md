# FloatOS for CC: Tweaked

Sistema operativo con interfaz de ventanas flotantes estilo *Float OS* disenado para **CC: Tweaked** (Minecraft 1.21.1 / `cc-tweaked-1.21.1-forge-1.122.0`).

- **Monitor principal abajo (`bottom`)**: se vincula automaticamente al monitor conectado debajo de la computadora (con escala `0.5` para maxima densidad).
- **Consola companera en la computadora**: muestra estado de red, peers, ventana activa y reenvia todo tu teclado fisico al monitor inferior.
- **FloatMesh / FloatChat**: comunicacion entre multiples sistemas conectados al mismo modem (wired, wireless o ender) con canales (`#general`, `#ops`, personalizados), mensajes privados (`@DM`) con confirmacion `[OK]`, `Buzz` con sonido y transferencia de archivos entre computadoras.
- **Teclado tactil en pantalla (OSK)**, soporte nativo para **Linked Typewriter** (*Create: Aeronautics* — escribe directo en cualquier app sin abrir la GUI de la PC) y **modo Float Move** para mover ventanas con `monitor_touch`.

---

## Instalacion en 1 solo comando

En cualquier computadora avanzada de CC: Tweaked, ejecuta:

```text
wget run https://raw.githubusercontent.com/pepitoelinsano13-bot/floatos-cc/main/install.lua
```

Para actualizar sin perder configuracion ni historial de chat:

```text
wget run https://raw.githubusercontent.com/pepitoelinsano13-bot/floatos-cc/main/install.lua --update
```

---

## Hardware recomendado

```text
       [ Modem (wired / wireless / ender) ]  <-- cualquier lado
                   |
         [ Advanced Computer ]   <-- consola companera + teclado fisico
                   |
   +-----------------------------------+
   |   Advanced Monitor (side: bottom) |   <-- UI tactil FloatOS (ej. 3x2 o 4x3)
   +-----------------------------------+
```

Tambien puedes agregar un `Speaker` para recibir alertas sonoras en mensajes y `Buzz`.

---

## Apps incluidas

| App | Descripcion |
|-----|-------------|
| **FloatChat** | Mensajeria mesh por modem: canales, DMs con ACK `[OK]`, Buzz y envio de archivos |
| **FloatWeb** | Navegador de internet asincrono (HTTP): busquedas DuckDuckGo Lite + fallback Wikipedia ES, enlaces clicables, favoritos y guardar/imprimir paginas |
| **FloatTube** | Videos de YouTube (mosaico Teletext 2x3) + audio DFPWM en `Speaker` (via `./start_floattube.sh`) o streaming `.dfpwm` directo |
| **FloatPrint** | Imprime libros multipagina en un `Printer` conectado a cualquier lado (con pausa automatica si se llena la bandeja de 6 hojas o falta tinta/papel) |
| **FloatFiles** | Explorador de archivos con crear, borrar, editar, ejecutar `.lua`, imprimir y enviar por modem |
| **FloatTerm** | Shell real de CraftOS dentro de una ventana flotante (`vterm`) |
| **FloatCode** | Editor Lua multilinea con resaltado de sintaxis y boton `Run` |
| **Control IO** | Inspector de perifericos, control Redstone analogico/digital (6 lados) y diagnostico Mesh |
| **SysMon** | Uso de disco, trafico TX/RX, uptime y administrador de ventanas |
| **FloatCalc** | Calculadora tactil con historial |
| **Settings** | 4 temas (`Midnight`, `Aero Frost`, `Cyber Cobalt`, `Amber Cockpit`), monitor, escala, perfil y actualizacion OTA |

## Atajos de teclado (desde la computadora)

- `F1`: FloatChat
- `F2`: FloatFiles
- `F3`: FloatTerm
- `F4`: Settings
- `F5`: App Launcher
- `F6`: SysMon
- `F7`: FloatWeb (Navegador)
- `F8`: FloatPrint (Impresora de libros)
- `F9`: FloatTube (YouTube + Speaker)
- `F12`: Salir limpiamente a CraftOS
- `DEL` / `TAB` durante el splash de arranque: abortar a CraftOS

## Modo Float Move (tactil en el monitor)

1. Toca la barra de titulo (o `[M]`) de una ventana. La barra se ilumina en amarillo.
2. Toca cualquier punto del escritorio para moverla ahi.
