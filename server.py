import json
import math
import os
import re
import sqlite3
from contextlib import closing
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlsplit

DATABASE = Path(
    os.environ.get(
        "GUARDIAN_DB_PATH",
        str(Path(__file__).with_name("guardian.db")),
    )
)
ORIGIN = os.environ.get(
    "GUARDIAN_ORIGIN",
    "http://127.0.0.1:8080",
).rstrip("/")
HEALTH = "/api/health-readings"


def connect():
    db = sqlite3.connect(DATABASE)
    db.row_factory = sqlite3.Row
    return db


def initialize():
    with closing(connect()) as db, db:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS health_readings (
                id INTEGER PRIMARY KEY,
                pulse INTEGER NOT NULL,
                temperature REAL NOT NULL,
                recorded_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS expedition (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                water REAL NOT NULL,
                battery INTEGER NOT NULL,
                outside_temp REAL NOT NULL,
                title TEXT NOT NULL,
                departure TEXT NOT NULL,
                destination TEXT NOT NULL,
                distance REAL NOT NULL
            );

            CREATE TABLE IF NOT EXISTS preparation_tasks (
                id INTEGER PRIMARY KEY,
                label TEXT NOT NULL,
                done INTEGER NOT NULL DEFAULT 0
            );

            INSERT OR IGNORE INTO expedition
            VALUES (1, 2.4, 68, 38, 'Route Nord', 'Camp de base', 'Crête nord', 6.4);

            INSERT OR IGNORE INTO preparation_tasks (id, label) VALUES
                (1, 'Vérifier la réserve d’eau'),
                (2, 'Contrôler la batterie'),
                (3, 'Vérifier la radio'),
                (4, 'Contrôler la trousse de secours');
        """)


def number(data, key, minimum, maximum, integer=False):
    value = data.get(key)
    if type(value) not in (int, float) or not minimum <= value <= maximum:
        raise ValueError(f"Valeur invalide pour {key}.")
    if not math.isfinite(value) or (integer and type(value) is not int):
        raise ValueError(f"Valeur invalide pour {key}.")
    return value


def label(data, key):
    value = data.get(key)
    if not isinstance(value, str) or not 1 <= len(value.strip()) <= 80:
        raise ValueError(f"Texte invalide pour {key}.")
    return value.strip()


class GuardianHandler(BaseHTTPRequestHandler):
    def end_headers(self):
        self.send_header("Vary", "Origin")
        if self.headers.get("Origin") == ORIGIN:
            self.send_header("Access-Control-Allow-Origin", ORIGIN)
            self.send_header(
                "Access-Control-Allow-Methods",
                "GET, POST, PUT, DELETE, OPTIONS",
            )
            self.send_header("Access-Control-Allow-Headers", "Content-Type")
        super().end_headers()

    def reply(self, status, payload):
        body = json.dumps(payload, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Cache-Control", "no-store")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def read_body(self):
        size = int(self.headers.get("Content-Length", "0"))
        if not 1 <= size <= 8192:
            raise ValueError("Taille de requête invalide.")
        data = json.loads(self.rfile.read(size))
        if not isinstance(data, dict):
            raise ValueError("Objet JSON attendu.")
        return data

    def do_OPTIONS(self):
        self.send_response(204)
        self.end_headers()

    def do_GET(self):
        self.dispatch("GET")

    def do_POST(self):
        self.dispatch("POST")

    def do_PUT(self):
        self.dispatch("PUT")

    def do_DELETE(self):
        self.dispatch("DELETE")

    def dispatch(self, method):
        path = urlsplit(self.path).path
        origin = self.headers.get("Origin")
        if method != "GET" and origin not in (None, ORIGIN):
            self.reply(403, {"error": "Origine non autorisée."})
            return

        try:
            data = self.read_body() if method in ("POST", "PUT") else {}
            with closing(connect()) as db, db:
                status, payload = self.route(db, method, path, data)
        except ValueError as error:
            self.reply(400, {"error": str(error)})
            return
        except sqlite3.Error:
            self.reply(500, {"error": "La base de données est indisponible."})
            return

        self.reply(status, payload)

    def route(self, db, method, path, data):
        if method == "GET" and path == "/api/dashboard":
            expedition = db.execute(
                "SELECT * FROM expedition WHERE id = 1"
            ).fetchone()
            tasks = db.execute(
                "SELECT id, label, done FROM preparation_tasks ORDER BY id"
            ).fetchall()
            latest = db.execute(
                "SELECT * FROM health_readings ORDER BY id DESC LIMIT 1"
            ).fetchone()
            return 200, {
                "expedition": dict(expedition),
                "tasks": [dict(task) for task in tasks],
                "latest_health": dict(latest) if latest else None,
            }

        if method == "PUT" and path == "/api/resources":
            db.execute(
                """UPDATE expedition
                   SET water = ?, battery = ?, outside_temp = ?
                   WHERE id = 1""",
                (
                    number(data, "water", 0, 10000),
                    number(data, "battery", 0, 100, integer=True),
                    number(data, "outside_temp", -100, 100),
                ),
            )
            return 200, {"ok": True}

        if method == "PUT" and path == "/api/mission":
            db.execute(
                """UPDATE expedition
                   SET title = ?, departure = ?, destination = ?, distance = ?
                   WHERE id = 1""",
                (
                    label(data, "title"),
                    label(data, "departure"),
                    label(data, "destination"),
                    number(data, "distance", 0, 10000),
                ),
            )
            return 200, {"ok": True}

        task = re.fullmatch(r"/api/tasks/([1-9][0-9]{0,17})", path)
        if task and method == "PUT":
            if type(data.get("done")) is not bool:
                raise ValueError("Une valeur vraie ou fausse est attendue.")
            cursor = db.execute(
                "UPDATE preparation_tasks SET done = ? WHERE id = ?",
                (int(data["done"]), int(task[1])),
            )
            if cursor.rowcount:
                return 200, {"ok": True}

        if path == HEALTH and method == "GET":
            rows = db.execute(
                "SELECT * FROM health_readings ORDER BY id DESC"
            ).fetchall()
            return 200, {"readings": [dict(row) for row in rows]}

        if path == HEALTH and method == "POST":
            pulse = number(data, "pulse", 1, 300, integer=True)
            temperature = number(data, "temperature", 20, 50)
            cursor = db.execute(
                "INSERT INTO health_readings (pulse, temperature) VALUES (?, ?)",
                (pulse, temperature),
            )
            return 201, {"id": cursor.lastrowid}

        reading = re.fullmatch(r"/api/health-readings/([1-9][0-9]{0,17})", path)
        if reading and method == "PUT":
            pulse = number(data, "pulse", 1, 300, integer=True)
            temperature = number(data, "temperature", 20, 50)
            cursor = db.execute(
                """UPDATE health_readings
                   SET pulse = ?, temperature = ?
                   WHERE id = ?""",
                (pulse, temperature, int(reading[1])),
            )
            if cursor.rowcount:
                return 200, {"ok": True}

        if reading and method == "DELETE":
            cursor = db.execute(
                "DELETE FROM health_readings WHERE id = ?",
                (int(reading[1]),),
            )
            if cursor.rowcount:
                return 200, {"ok": True}

        return 404, {"error": "Élément ou route introuvable."}


if __name__ == "__main__":
    host = os.environ.get("HOST", "127.0.0.1")
    port = int(os.environ.get("PORT", "8000"))

    initialize()
    with ThreadingHTTPServer((host, port), GuardianHandler) as server:
        print(f"Desert Guardian · http://{host}:{port}", flush=True)
        server.serve_forever()