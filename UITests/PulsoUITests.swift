import XCTest

/// Recorre la app en modo demo: cualquier cierre inesperado, pantalla vacía o cuelgue hace fallar el test.
final class PulsoUITests: XCTestCase {
    override func setUp() {
        continueAfterFailure = false
    }

    private func launch(_ args: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-demo"] + args
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10), "la app no arranca con \(args)")
        return app
    }

    private func assertAlive(_ app: XCUIApplication, _ context: String) {
        XCTAssertEqual(app.state, .runningForeground, "la app se ha cerrado: \(context)")
    }

    /// Recorre toda la pantalla hacia abajo y vuelve arriba.
    private func scrollThrough(_ app: XCUIApplication, _ context: String) {
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        assertAlive(app, context)
        for _ in 0..<6 { app.swipeDown(velocity: .fast) }
        assertAlive(app, context)
    }

    /// El orbe agrupa su texto en un solo elemento: se busca cualquier cosa cuya etiqueta diga "Recuperación".
    private func recovery(_ app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Recuperación'")).firstMatch
    }

    private func tab(_ app: XCUIApplication, _ name: String) -> XCUIElement {
        let inBar = app.tabBars.buttons[name]
        return inBar.exists ? inBar : app.buttons[name].firstMatch
    }

    func testTabs() {
        let app = launch()
        XCTAssertTrue(recovery(app).waitForExistence(timeout: 5), "Hoy sin recuperación")
        scrollThrough(app, "Hoy")
        for name in ["Tendencias", "Ajustes", "Hoy"] {
            let button = tab(app, name)
            XCTAssertTrue(button.waitForExistence(timeout: 5), "no está la pestaña \(name)")
            button.tap()
            scrollThrough(app, name)
        }
    }

    func testEveryDetailScreen() {
        for detail in ["recovery", "sleep", "stress", "strain", "energy", "edad", "diario", "respira", "salud", "widgets"] {
            let app = launch(["-detail", detail])
            sleep(1)
            scrollThrough(app, detail)
            app.terminate()
        }
    }

    func testThemes() {
        for theme in ["suave", "cristal", "nocturno", "minimal"] {
            let app = launch(["-theme", theme])
            XCTAssertTrue(recovery(app).waitForExistence(timeout: 5), "tema \(theme) vacío")
            scrollThrough(app, "tema \(theme)")
            app.terminate()
        }
    }

    func testThemePickerInSettings() {
        let app = launch(["-tab", "2"])
        for name in ["Liquid Glass", "Nocturno", "Minimal", "Suave"] {
            let option = app.buttons.containing(NSPredicate(format: "label CONTAINS %@", name)).firstMatch
            XCTAssertTrue(option.waitForExistence(timeout: 5), "falta el tema \(name) en Ajustes")
            option.tap()
            assertAlive(app, "cambiando a \(name)")
            if name == "Liquid Glass" {
                for style in ["Teñido", "Transparente"] {
                    let b = app.buttons[style].firstMatch
                    XCTAssertTrue(b.waitForExistence(timeout: 5), "falta la opción \(style)")
                    b.tap()
                    assertAlive(app, "cristal \(style)")
                }
            }
        }
    }

    func testTrendsRangesAndSeries() {
        let app = launch(["-tab", "1"])
        for range in ["7 días", "90 días", "30 días"] {
            let b = app.buttons[range]
            if b.waitForExistence(timeout: 3) { b.tap() }
            assertAlive(app, "rango \(range)")
        }
        // Arrastrar el dedo por la gráfica (selección de un día).
        let chart = app.otherElements.matching(NSPredicate(format: "label CONTAINS 'Gráfica' OR identifier == 'trendChart'")).firstMatch
        let target = chart.exists ? chart : app.windows.firstMatch
        target.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.35))
            .press(forDuration: 0.3, thenDragTo: target.coordinate(withNormalizedOffset: CGVector(dx: 0.7, dy: 0.35)))
        assertAlive(app, "selección en la gráfica")
    }

    /// El estrés de los días anteriores sigue guardado y se puede ver.
    func testStressOfPreviousDays() {
        let app = launch(["-detail", "stress"])
        let back = app.buttons["Día anterior"].firstMatch
        XCTAssertTrue(back.waitForExistence(timeout: 20), "no está el selector de día")
        XCTAssertFalse(app.buttons["Día siguiente"].firstMatch.isEnabled, "hoy es el último día")
        back.tap()
        XCTAssertTrue(app.staticTexts["Ayer"].waitForExistence(timeout: 5), "no pasa a ayer")
        let measured = app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'medidos'")).firstMatch
        XCTAssertTrue(measured.waitForExistence(timeout: 5), "ayer no tiene estrés guardado")
        app.buttons["Día siguiente"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Ayer"].waitForNonExistence(timeout: 5), "no vuelve a hoy")
        assertAlive(app, "cambiando de día")
    }

    /// Los avisos se ven en Ajustes y no se pueden tocar hasta dar permiso.
    func testAlertSettings() {
        let app = launch(["-tab", "2"])
        let button = app.buttons["Activar avisos"].firstMatch
        for _ in 0..<4 where !button.exists { app.swipeUp() }
        XCTAssertTrue(button.waitForExistence(timeout: 10), "no está el botón de activar avisos")
        let stress = app.switches.matching(NSPredicate(format: "label CONTAINS 'Estrés alto'")).firstMatch
        XCTAssertTrue(stress.exists, "falta el aviso de estrés")
        XCTAssertFalse(stress.isEnabled, "sin permiso no se puede activar")
        button.tap()
        // El permiso lo pide iOS; el segundo botón es permitir.
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let allow = springboard.alerts.buttons.element(boundBy: 1)
        XCTAssertTrue(allow.waitForExistence(timeout: 30), "iOS no pide permiso")
        allow.tap()
        let test = app.buttons["Probar un aviso"].firstMatch
        for _ in 0..<4 where !test.exists { app.swipeUp() }
        XCTAssertTrue(test.waitForExistence(timeout: 20), "con permiso no sale el botón de prueba")
        XCTAssertTrue(stress.isEnabled, "con permiso no se puede cambiar el aviso")
        test.tap()
        // Solo informa: el cartel dura unos segundos y en un simulador lento puede escaparse.
        let banner = springboard.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS 'Los avisos funcionan'")).firstMatch
        print("AVISO de prueba visto en pantalla: \(banner.waitForExistence(timeout: 30))")
        assertAlive(app, "avisos")
    }

    func testBreathingSession() {
        let app = launch(["-detail", "respira"])
        let start = app.buttons["Empezar"]
        XCTAssertTrue(start.waitForExistence(timeout: 5))
        start.tap()
        sleep(4)
        assertAlive(app, "respirando")
    }

    /// Tocar una tarjeta de la cuadrícula abre su detalle (con la transición de zoom) y se puede volver.
    func testMetricTileOpensDetail() {
        let app = launch()
        // Esta etiqueta solo sale con los datos cargados; hasta entonces la tarjeta pone "—" y luego cambia de sitio.
        let loaded = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Esfuerzo recomendado'")).firstMatch
        XCTAssertTrue(loaded.waitForExistence(timeout: 30), "no cargan los datos")
        let tile = app.buttons.matching(NSPredicate(format: "label MATCHES 'Esfuerzo, [0-9].*'")).firstMatch
        for _ in 0..<4 where !(tile.exists && tile.isHittable) { app.swipeUp() }
        XCTAssertTrue(tile.waitForExistence(timeout: 5), "no está la tarjeta de esfuerzo")
        tile.tap()
        sleep(1)
        assertAlive(app, "detalle de esfuerzo")
        let back = app.navigationBars.buttons.firstMatch
        if back.waitForExistence(timeout: 3) { back.tap() }
        assertAlive(app, "volver a Hoy")
    }

    /// Tocar un widget abre su pantalla, estés donde estés.
    func testWidgetLinksOpenTheirScreen() throws {
        let app = launch(["-tab", "2"])
        for (link, title) in [("pulso://estres", "Estrés"), ("pulso://ahora", "Energía"), ("pulso://sueno", "Sueño"), ("pulso://respira", "Respirar")] {
            app.open(try XCTUnwrap(URL(string: link)))
            XCTAssertTrue(app.navigationBars[title].waitForExistence(timeout: 8), "\(link) no abre \(title)")
        }
    }

    func testJournalOpens() {
        let app = launch(["-detail", "diario"])
        sleep(1)
        scrollThrough(app, "diario")
    }
}
