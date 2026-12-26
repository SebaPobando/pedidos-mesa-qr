"""
Prueba de extremo a extremo (E2E) del pedido desde la mesa, con navegadores de
verdad (Playwright + Chromium): un CELULAR (iPhone emulado) y el PC de la BARRA.

    pip install playwright
    playwright install chromium
    python pruebas/carga/preparar_carga.py         # mesas 951-965 y el barista de prueba
    python pruebas/carga/servidor_carga.py         # (otra terminal) app en el puerto 5001
    python pruebas/e2e/flujo_mesa_e2e.py           # esta prueba
    python pruebas/carga/preparar_carga.py limpiar # al final

Recorre lo que hace una persona, incluido el JavaScript (mesa.js y barra.js),
que el cliente de pruebas de Flask no ejecuta:
  celular: abre el QR → Agregar → Ver pedido → nota y nombre → Enviar a la barra
  barra:   inicia sesión → ve llegar la tarjeta con la nota → Aceptar → Entregado
  celular: el seguimiento pasa solo a «En preparación» y a «Entregado».
Mide cuánto tarda la tarjeta en aparecer en la barra (RNF01) y guarda capturas
en pruebas/e2e/capturas/. Solo contra el servidor LOCAL.
"""
import json
import os
import sys
import tempfile
import time

from playwright.sync_api import expect, sync_playwright

BASE = sys.argv[1] if len(sys.argv) > 1 else "http://127.0.0.1:5001"
if not BASE.startswith(("http://127.0.0.1", "http://localhost")):
    sys.exit("✗ La prueba E2E solo corre contra el servidor local.")
DATOS = json.load(open(os.path.join(tempfile.gettempdir(), "lucky_carga.json"), encoding="utf-8"))
CAPTURAS = os.path.join(os.path.dirname(os.path.abspath(__file__)), "capturas")
os.makedirs(CAPTURAS, exist_ok=True)
NOTA = "sin azúcar (E2E)"
ok = fallas = 0


def prueba(nombre, condicion):
    global ok, fallas
    if condicion:
        ok += 1
        print("  ✓", nombre)
    else:
        fallas += 1
        print("  ✗", nombre)


def intenta(fn):
    try:
        fn()
        return True
    except Exception as e:  # noqa: BLE001
        print("     ·", str(e).splitlines()[0][:160])
        return False


with sync_playwright() as p:
    nav = p.chromium.launch()
    cel = nav.new_context(**p.devices["iPhone 13"]).new_page()
    barra = nav.new_context(viewport={"width": 1366, "height": 900}).new_page()
    token = DATOS["tokens"][0]

    print("\nE2E · el cliente pide desde su celular")
    cel.goto(f"{BASE}/mesa/{token}")
    prueba("el QR abre la carta de la mesa 951", intenta(lambda: expect(cel.get_by_text("Mesa 951").first).to_be_visible()))
    agregar = cel.locator("[data-agregar]:visible").first
    prueba("toca «Agregar» en un producto", intenta(lambda: agregar.click()))
    prueba("aparece «Ver pedido» abajo, con el total (mesa.js)",
           intenta(lambda: expect(cel.locator("[data-ver-pedido-btn]")).to_be_visible()))
    cel.locator("[data-ver-pedido-btn]").click()
    prueba("se abre la revisión del pedido", intenta(lambda: expect(cel.locator("[data-revision-titulo]")).to_be_visible()))
    prueba("escribe una nota en el producto", intenta(lambda: cel.locator(".linea__nota").first.fill(NOTA)))
    cel.locator("#nombre").fill("E2E")
    cel.screenshot(path=os.path.join(CAPTURAS, "1_celular_revision.png"), full_page=True)

    print("\nE2E · la barra lo recibe")
    barra.goto(f"{BASE}/login")
    barra.fill("input[name=email]", DATOS["email"])
    barra.fill("input[name=password]", DATOS["clave"])
    barra.locator("form:has(input[name=password]) [type=submit]").click()
    barra.goto(f"{BASE}/barra")
    prueba("el barista entra a la barra", intenta(lambda: expect(barra.get_by_role("heading", name="Barra")).to_be_visible()))

    cel.locator("[data-enviar]").click()
    t0 = time.time()
    prueba("al enviar, el celular muestra el seguimiento", intenta(lambda: cel.wait_for_url("**/pedido/**", timeout=10000)))
    codigo = cel.locator(".seguimiento__codigo").inner_text().strip()
    prueba(f"con el código del pedido ({codigo})", codigo.startswith("M951-"))
    prueba("el seguimiento marca «Recibido»", intenta(lambda: expect(cel.locator("[aria-current=step]")).to_contain_text("Recibido")))

    tarjeta = barra.locator("article.comanda", has_text=codigo)
    llego = intenta(lambda: expect(tarjeta).to_be_visible(timeout=15000))
    segundos = time.time() - t0
    prueba(f"la tarjeta aparece sola en la barra en {segundos:.1f} s (RNF01: 5 s o menos)", llego and segundos <= 5)
    prueba("la tarjeta trae la nota del cliente", intenta(lambda: expect(tarjeta).to_contain_text(NOTA)))
    barra.screenshot(path=os.path.join(CAPTURAS, "2_barra_llega.png"))

    print("\nE2E · la barra lo atiende y el cliente lo ve")
    tarjeta.locator(".comanda__avanzar").click()
    prueba("«Aceptar» deja la tarjeta en preparación, sin recargar",
           intenta(lambda: expect(tarjeta).to_contain_text("En preparación", timeout=10000)))
    t1 = time.time()
    prueba("el celular pasa solo a «En preparación»",
           intenta(lambda: expect(cel.locator("[aria-current=step]")).to_contain_text("En preparación", timeout=15000)))
    print(f"     · el celular se enteró en {time.time() - t1:.1f} s")
    cel.screenshot(path=os.path.join(CAPTURAS, "3_celular_en_preparacion.png"), full_page=True)
    tarjeta.locator(".comanda__avanzar").click()
    prueba("«Entregado» saca la tarjeta de la barra", intenta(lambda: expect(tarjeta).to_have_count(0, timeout=10000)))
    prueba("el celular pasa solo a «Entregado»",
           intenta(lambda: expect(cel.locator("[aria-current=step]", has_text="Entregado")
                                  .or_(cel.get_by_text("¡Entregado!")).first).to_be_visible(timeout=15000)))
    cel.screenshot(path=os.path.join(CAPTURAS, "4_celular_entregado.png"), full_page=True)
    nav.close()

print(f"\n{ok} bien, {fallas} mal")
sys.exit(1 if fallas else 0)
