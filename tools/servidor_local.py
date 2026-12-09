# Servidor local de desarrollo: igual que `python -m http.server`, pero sin caché,
# para que el navegador cargue siempre la última versión de los .js y .html.
# Aplica además las cabeceras de seguridad de vercel.json, para probar en local
# lo mismo que sirve Vercel (Content-Security-Policy incluida).
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
import json
import os

RAIZ = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))  # tools/ → raíz del proyecto


def cabeceras_vercel():
    try:
        with open(os.path.join(RAIZ, "vercel.json"), encoding="utf-8") as f:
            conf = json.load(f)
        return [(h["key"], h["value"]) for r in conf.get("headers", []) for h in r["headers"]
                if h["key"] not in ("Cache-Control", "Strict-Transport-Security")]
    except (OSError, ValueError, KeyError):
        return []


class SinCache(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Cache-Control", "no-store, must-revalidate")
        for k, v in cabeceras_vercel():
            self.send_header(k, v)
        super().end_headers()


if __name__ == "__main__":
    os.chdir(RAIZ)
    ThreadingHTTPServer(("127.0.0.1", 5500), SinCache).serve_forever()
