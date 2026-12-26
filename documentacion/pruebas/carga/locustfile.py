"""
Prueba de carga de los pedidos desde la mesa (RNF02): 15 mesas y 2 barras a la vez.

    locust -f pruebas/carga/locustfile.py --headless -u 17 -r 17 -t 3m --host http://127.0.0.1:5001 --csv pruebas/carga/resultado

Cada MESA (15) abre la carta del QR, envía un pedido de 1 a 3 productos cada
20-40 s y, mientras tanto, consulta su seguimiento cada 5 s y el estado de la
mesa cada 15 s, como lo hacen mesa.js y el seguimiento en el celular.
Cada BARRA (2) entra con el barista de prueba, consulta /barra/pedidos?desde=
cada 3 s, como barra.js, y acepta y entrega los pedidos que le llegan.

Antes: python pruebas/carga/preparar_carga.py y python pruebas/carga/servidor_carga.py
"""
import json
import os
import random
import re
import tempfile
import time

from locust import HttpUser, between, constant, events, task

DATOS = json.load(open(os.path.join(tempfile.gettempdir(), "lucky_carga.json"), encoding="utf-8"))
_tokens = list(DATOS["tokens"])
CSRF = re.compile(r'name="csrf" value="([^"]+)"')


def csrf_de(html):
    m = CSRF.search(html or "")
    return m.group(1) if m else ""


class Mesa(HttpUser):
    fixed_count = 15
    wait_time = constant(1)

    def on_start(self):
        self.token = _tokens.pop(0) if _tokens else random.choice(DATOS["tokens"])
        r = self.client.get(f"/mesa/{self.token}", name="GET /mesa/[token] (carta)")
        self.csrf = csrf_de(r.text)
        self.clave = None
        ahora = time.time()
        self.prox_pedido = ahora + random.uniform(2, 15)
        self.prox_seguimiento = ahora + 5
        self.prox_estado_mesa = ahora + 15

    @task
    def ciclo(self):
        ahora = time.time()
        if ahora >= self.prox_pedido:
            self.prox_pedido = ahora + random.uniform(20, 40)
            elegidos = random.sample(DATOS["productos"], k=min(len(DATOS["productos"]), random.randint(1, 3)))
            items = json.dumps([{"id": p, "cantidad": 1} for p in elegidos])
            with self.client.post(f"/mesa/{self.token}/pedido", data={"csrf": self.csrf, "items": items, "nombre": "Carga"},
                                  allow_redirects=False, name="POST /mesa/[token]/pedido", catch_response=True) as r:
                destino = r.headers.get("Location", "")
                if r.status_code == 302 and "/pedido/" in destino:
                    self.clave = destino.split("/pedido/")[1].split("?")[0]
                    r.success()
                else:
                    r.failure(f"No se creó el pedido ({r.status_code} → {destino})")
        if self.clave and ahora >= self.prox_seguimiento:
            self.prox_seguimiento = ahora + 5
            self.client.get(f"/pedido/{self.clave}/estado", name="GET /pedido/[clave]/estado")
        if ahora >= self.prox_estado_mesa:
            self.prox_estado_mesa = ahora + 15
            self.client.get(f"/mesa/{self.token}/estado", name="GET /mesa/[token]/estado")


class Barra(HttpUser):
    fixed_count = 2
    wait_time = constant(3)

    def on_start(self):
        r = self.client.get("/login", name="GET /login")
        r = self.client.post("/login", data={"csrf": csrf_de(r.text), "email": DATOS["email"], "password": DATOS["clave"]},
                             name="POST /login")
        r = self.client.get("/barra", name="GET /barra")
        self.csrf = csrf_de(r.text)
        self.desde = None
        self.vistos = {}

    @task
    def consultar(self):
        url = "/barra/pedidos" + (f"?desde={self.desde}" if self.desde else "")
        with self.client.get(url, name="GET /barra/pedidos?desde=", catch_response=True) as r:
            try:
                cuerpo = r.json()
            except ValueError:
                r.failure(f"La barra no devolvió JSON ({r.status_code})")
                return
            self.desde = cuerpo.get("desde")
            for p in cuerpo.get("pedidos", []):
                if p.get("abierto"):
                    self.vistos[p["id"]] = p.get("estado")
        # El primero que lo vea lo atiende; si la otra barra ya lo movió, recibe 409 (está bien).
        for pid, estado in list(self.vistos.items()):
            siguiente = {"recibido": "en_preparacion", "en_preparacion": "entregado"}.get(estado)
            if not siguiente:
                self.vistos.pop(pid, None)
                continue
            with self.client.post(f"/barra/pedido/{pid}/estado", data={"csrf": self.csrf, "estado": siguiente, "visto": estado},
                                  headers={"Accept": "application/json", "X-Requested-With": "fetch"},
                                  allow_redirects=False, name="POST /barra/pedido/[id]/estado", catch_response=True) as r:
                if r.status_code in (200, 302, 409):
                    r.success()
                else:
                    r.failure(f"{r.status_code}")
            self.vistos[pid] = siguiente if siguiente != "entregado" else None
            if siguiente == "entregado":
                self.vistos.pop(pid, None)
            break  # un cambio por ciclo, como una persona
