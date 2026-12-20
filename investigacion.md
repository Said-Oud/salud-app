# App propia de salud: informe de investigación (20/12/2026)

Para: Apple Watch Ultra 4 + Whoop 5.0, solo uso personal, sin pagar, sin Mac.

## 1. Conclusiones rápidas

1. **Instalación: SideStore, no LiveContainer.** LiveContainer no admite extensiones (widgets, Centro de Control) y no aplica los permisos de la app que lleva dentro, así que no tendría HealthKit. Queda descartado.
2. **HealthKit ya lo tenemos resuelto** con nuestro SideStore parcheado (`sidestore-hk`, funciona desde el 10/12). Los App Groups, que hacen falta para los widgets, ya los admite SideStore con cuenta gratuita.
3. **El problema gordo es la app del reloj.** SideStore cambia el identificador de la app del iPhone y de sus extensiones, pero no el de la app del reloj, y la instalación falla (`InvalidCompanionAppBundleIdentifier`, `WatchKitAppBundleIDNotPrefixed`); es el issue #1830, abierto el 17/12 y sin arreglo. Otro informe dice que además no añade el UDID del Watch al perfil (error 0xe8008015). **Como ya mantenemos nuestra propia versión de SideStore, podemos parchear las dos cosas igual que hicimos con HealthKit.** Apple sí permite apps de reloj con cuenta gratuita: el fallo es solo de SideStore.
4. **Límite de 3 apps activas:** SideStore ocupa 1 de las 3, así que nos quedan 2. Según el código de SideStore (`activeAppLimitIncludesExtensions`), desde iOS 13.5 las extensiones ya no ocupan apps activas; solo gastan App IDs de la cuenta, y la app del reloj también gasta uno. Aun así conviene **una sola extensión de widgets** (con todos los widgets dentro, incluidas las Live Activities y los controles) y una de complicaciones en el reloj.
5. **Whoop 5.0: hay tres vías, y se pueden combinar.**
   - **API oficial v2**: gratis con la membresía, OAuth y modo sandbox (hasta 10 usuarios, suficiente para ti). Da recuperación, HRV (RMSSD), FC en reposo, strain, sueño por fases y entrenamientos, con webhooks. **No da FC continua.** Límite de unas 100 peticiones por minuto.
   - **Lo que Whoop escribe en Salud**: FC en entrenamientos y en el sueño, FC en reposo una vez al día, sueño simplificado y entrenamientos. **No escribe HRV.**
   - **Bluetooth directo**: la FC en vivo va por el perfil BLE estándar y funciona en el 5.0. El protocolo completo (HRV, RR, SpO2, temperatura) solo está a medias en el 5.0 (proyecto NOOP). La correa solo se empareja con una app a la vez, así que tu app y la de Whoop chocarían, y una actualización de firmware puede romperlo.
   - **Recomendación:** API oficial + Salud, y la FC por BLE solo en vivo y de forma opcional. Nada de sustituir la app de Whoop.
6. **Apple Watch:** la HRV (SDNN) se mide de forma irregular, más o menos cada pocas horas y siempre al terminar una sesión de Respirar o Mindfulness. Con un entrenamiento abierto, la FC se mide cada ~5 s, pero gasta mucha batería y altera los anillos. Para medir el estrés de forma puntual, la app del reloj puede lanzar una sesión corta de mindfulness y así forzar una lectura de HRV.
7. **No hay que empezar de cero:** hay varias apps SwiftUI + HealthKit con estrés, recuperación y strain (ver punto 4).

## 2. Restricciones y cómo las sorteamos

- **Firma de 7 días:** SideStore la renueva solo por Wi-Fi. La app del reloj tiene que renovarse a la vez que la del iPhone; hay que comprobar que la renovación también reinstala la del reloj.
- **Compilar sin Mac:** GitHub Actions con `macos-15` y Xcode 26.3, como en sidestore-hk; el plan B es Codemagic. Se genera una IPA sin firmar y SideStore la firma.
- **Ciclo de pruebas:**
  - los algoritmos van en un paquete Swift aparte, sin HealthKit (como `StressCore` en stress-monitor-public), y se prueban con `swift test`; mejor en la VM Kali o en CI que en Windows, para mantener el PC limpio;
  - un modo demo con datos falsos para revisar la interfaz;
  - capturas de pantalla generadas en CI con el simulador;
  - instalar en el iPhone solo cuando haga falta.
- **Datos de los dos dispositivos:** HealthKit ya ordena las fuentes por prioridad. Nuestra app guarda de qué dispositivo viene cada dato y, cuando llevas los dos a la vez, elige uno según el tipo de dato: Watch para la HRV puntual y el estrés de día, Whoop para la recuperación y el sueño si lo llevas por la noche. Las líneas base van separadas por dispositivo, porque la HRV del Watch (SDNN) y la de Whoop (RMSSD) no se pueden comparar.
- **iCloud con cuenta gratuita:** CloudKit no está entre las capacidades de cuenta gratuita, así que hay que contar con guardar los datos solo en el iPhone (SwiftData) y exportar copias a mano.

## 3. Funciones de las apps de pago (lo que hay que cubrir)

- **Athlytic:** recuperación con HRV y FC en reposo nocturnas frente a una línea base de 60 días; esfuerzo objetivo del día según la recuperación; sueño (fases, deuda, constancia, latencia, eficiencia, sueño reparador, FC/HRV/respiración/SpO2 durante el sueño, sueño objetivo); estrés (FC en reposo durante los ratos sin actividad); calendario; más de 8 complicaciones y más de 11 widgets.
- **StressWatch:** estrés en tiempo real a partir de FC en reposo y HRV de Salud; avisos (con falsos positivos al moverse), respiración guiada.
- **Bevel:** recuperación, sueño con alarma inteligente, strain con objetivo personal, estrés de 0 a 100 en tiempo real, «Energy Bank» (energía acumulada del día que combina todo), diario de hábitos, entrenador de fuerza y coach con IA.
- **Whoop:** recuperación, strain de 0 a 21, sueño y necesidad de sueño, diario, informes semanales y mensuales, y estrés.
- **Gentler Streak y Training Today:** no he encontrado sus listas de funciones; son de carga de actividad y de disposición diaria, y se pueden mirar más adelante.
- **Lista de funciones propuesta** (en el orden del MVP de la sección 6):
  1. Hoy: anillos de recuperación, esfuerzo, sueño y estrés.
  2. Detalle de cada métrica con gráficas (Swift Charts) y línea base.
  3. Estrés durante el día, con gráfica por horas.
  4. Sueño.
  5. Esfuerzo y entrenamientos.
  6. Diario de hábitos y su relación con la recuperación.
  7. Tendencias semanales y mensuales.
  8. Widgets: inicio y bloqueo.
  9. App del reloj, con medición puntual y complicaciones.
  10. Respiración guiada.
  11. Datos de Whoop (API y BLE opcional).
  12. Alarma inteligente (más adelante).

## 4. Proyectos de los que partir

Las licencias hay que revisarlas antes de copiar código. Si no tienen licencia, solo sirven como referencia.

- **BohanRen2004/stress-monitor-public:** el más parecido a lo que queremos.
  - SwiftUI, HealthKit y Swift Charts, con app de reloj y complicaciones.
  - Algoritmos en un paquete aparte (`StressCore`, se prueba con `swift test`) y documentados en `docs/ALGORITHM.md`.
  - Estrés: HRV en vigilia frente a una línea base de 30 días. Recuperación: 55 % HRV del sueño + 25 % FC en reposo + 20 % sueño. Strain: TRIMP de Edwards, de 0 a 21.
  - Validado con el dataset WESAD.
  - Es muy nuevo (1 commit) y no tiene licencia visible.
- **dpatel511/Soma:**
  - Fórmulas explícitas y con tests: recuperación = 0,40·HRV + 0,25·FC en reposo + 0,25·sueño + 0,10·strain; strain por zonas de FC con capacidad adaptativa; sueño con 6 componentes.
  - Tiene widgets y CI; no tiene app de reloj.
- **bad0001/tempo-ios:** referencia de arquitectura completa (SwiftData, WatchConnectivity, widgets, complicaciones, App Intents). Tiene un servidor y funciones sociales que no necesitamos, y la licencia es contradictoria.
- **NOOP (ujix/noop, fork de ryanbr/noop):** el mejor para el Bluetooth de Whoop.
  - Recuperación con z-score de HRV y strain con Karvonen + TRIMP.
  - Tiene código para iOS, reloj y widgets.
  - Licencia PolyForm Noncommercial: sirve para uso personal, pero no es open source de verdad.
- **Documentación del protocolo BLE de Whoop:** bWanShiTong/reverse-engineering-whoop-post (Whoop 4.0) y OpenStrap/edge (Flutter).
- No los he podido abrir (dan 404 o son privados): GustavWex/thru-app, alvintang93/111 (Margin, para Ultra 2) e itsmetoddie/Stretheo.

## 5. Interfaz estilo Apple

- Lo que hay en tu vault («Liquid Glass for React») es para web: sirve de inspiración, no se puede reutilizar.
- En nativo lo tenemos casi todo hecho:
  - SwiftUI con el Liquid Glass de iOS 26 (`.glassEffect()`, barras de pestañas y de herramientas del sistema);
  - Swift Charts;
  - SF Symbols;
  - en el reloj, las vistas estándar de watchOS 26 y `Gauge` para los anillos.
- La idea es imitar el estilo de la app Salud y de Fitness, sin librerías de terceros.

## 6. Arquitectura y fases propuestas

- **Estructura:**
  - app iOS (SwiftUI + SwiftData);
  - paquete `HealthCore` con los algoritmos puros, que se prueban fuera del Mac;
  - extensión de widgets (inicio, bloqueo, Live Activity y control);
  - app de watchOS con su extensión de complicaciones;
  - WatchConnectivity para pasar las líneas base entre iPhone y reloj;
  - App Group para que los widgets lean los datos de la app.
- **Fase 0, prueba de viabilidad (siguiente paso):**
  1. Parchear nuestra versión de SideStore para que también cambie los identificadores de la app del reloj y registre el UDID del Watch.
  2. Compilar en CI una app mínima: iPhone + reloj + widget + HealthKit.
  3. Instalarla y comprobar que llega al Watch y que sobrevive a una renovación de firma.
- **Fase 1:** solo iPhone. Lectura de HealthKit, `HealthCore` (recuperación, estrés, sueño, esfuerzo), pantalla Hoy y widgets.
- **Fase 2:** app del reloj y complicaciones.
- **Fase 3:** Whoop por la API oficial y unión de los datos de los dos dispositivos.
- **Fase 4:** diario, tendencias, respiración, BLE de Whoop opcional y alarma inteligente.
- **Plan B si el parche de la app del reloj no sale:** hacer las fases 1, 3 y 4 solo con iPhone y widgets, que ya da casi todo lo que ofrecen Athlytic y Bevel.

## 7. Lo que no he podido comprobar

- Reddit está bloqueado para la extensión del navegador, y en X solo apareció el anuncio de NOOP (Whoop 5/MG, versión para iOS en camino).
- La cifra de «10 App IDs por semana» no aparece confirmada en las fuentes.
- No he podido leer la FAQ de SideStore (error de certificado) ni el soporte de Whoop (la página necesita JavaScript).
- Falta saber qué tipos escribe hoy Whoop en Salud: lo puedes ver en la app de Whoop, en Ajustes > Salud.

## Fuentes
- [SideStore #1830](https://github.com/SideStore/SideStore/issues/1830) · [HermesEnabler #54](https://github.com/pookjw/HermesEnabler/issues/54) · [AltStore App IDs](https://faq.altstore.io/altstore-classic/app-ids)
- [LiveContainer](https://github.com/LiveContainer/LiveContainer?tab=readme-ov-file) · [LiveContainer #245](https://github.com/LiveContainer/LiveContainer/issues/245)
- [WHOOP 101](https://developer.whoop.com/docs/whoop-101) · [WHOOP soporte API](https://developer.whoop.com/docs/developing/support) · [Terra: límites API WHOOP](https://tryterra.co/blog/whoop-api-data-access-permissions-limitations-2026) · [Terra: WHOOP → Apple Health](https://tryterra.co/blog/whoop-syncs-health-data-to-apple-health-ee298d328f41)
- [NOOP (ujix)](https://github.com/ujix/noop) · [Protocolo BLE Whoop](https://github.com/bWanShiTong/reverse-engineering-whoop-post) · [OpenStrap](https://github.com/OpenStrap/edge/wiki)
- [stress-monitor-public](https://github.com/BohanRen2004/stress-monitor-public) · [Soma](https://github.com/dpatel511/Soma) · [tempo-ios](https://github.com/bad0001/tempo-ios)
- [Foro Apple: FC en segundo plano](https://developer.apple.com/forums/thread/810690) · [Foro Apple: batería en entrenamientos](https://developer.apple.com/forums/thread/770968) · [PeakWatch: frecuencia de HRV](https://doc.peakwatch.co/en/guide/frequency-of-hrv-measurement.html) · [Widget + HealthKit](https://developer.apple.com/forums/thread/780673)
- [Athlytic](https://apps.apple.com/us/app/athlytic-ai-fitness-coach/id1543571755) · [Athlytic: cómo empezar](https://athlyticapp.helpscoutdocs.com/article/13-getting-started) · [StressWatch](https://apps.apple.com/app/6444737095) · [Bevel](https://apps.apple.com/app/id6456176249)
- [Swift en Windows](https://swift.org/install/windows/)
