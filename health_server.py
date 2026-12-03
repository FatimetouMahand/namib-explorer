from contextlib import closing
from html import escape
from http.server import ThreadingHTTPServer
from urllib.parse import urlsplit

from explorer_server import ExplorerHandler, initialize_explorer
from server import connect

HOST = "127.0.0.1"
PORT = 8000

ACTIVITY_ROUTE = "/api/health-activity"
CHECKINS_ROUTE = "/api/health-checkins"
MOTION_ROUTE = "/api/health-motion"

REMINDER_SECONDS = 1800
SIGNAL_TIMEOUT_SECONDS = 150


def initialize_health():
    initialize_explorer()

    with closing(connect()) as db, db:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS health_checkins (
                id INTEGER PRIMARY KEY,
                recorded_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            );

            CREATE TABLE IF NOT EXISTS health_activity (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                last_seen TEXT NOT NULL,
                last_interaction TEXT
            );

            CREATE TABLE IF NOT EXISTS health_motion (
                id INTEGER PRIMARY KEY CHECK (id = 1),
                last_gps_report TEXT NOT NULL,
                last_motion TEXT,
                moving INTEGER NOT NULL CHECK (moving IN (0, 1))
            );
        """)


def latest_checkin(db):
    row = db.execute("""
        SELECT recorded_at,
               CAST(strftime('%s', 'now') AS INTEGER)
               - CAST(strftime('%s', recorded_at) AS INTEGER) AS age_seconds
        FROM health_checkins
        ORDER BY id DESC
        LIMIT 1
    """).fetchone()
    return dict(row) if row else None


def format_timestamp(row, key):
    value = row[key] if row else None
    return escape(f"{value} UTC") if value else "Aucun relevé"


def read_monitoring(db):
    activity = db.execute("""
        SELECT last_seen, last_interaction,
               CAST(strftime('%s', 'now') AS INTEGER)
               - CAST(strftime('%s', last_seen) AS INTEGER) AS age_seconds
        FROM health_activity
        WHERE id = 1
    """).fetchone()

    motion = db.execute("""
        SELECT last_gps_report, last_motion, moving,
               CAST(strftime('%s', 'now') AS INTEGER)
               - CAST(strftime('%s', last_gps_report) AS INTEGER) AS age_seconds
        FROM health_motion
        WHERE id = 1
    """).fetchone()

    return {
        "activity": dict(activity) if activity else None,
        "motion": dict(motion) if motion else None,
        "checkin": latest_checkin(db),
    }


class HealthHandler(ExplorerHandler):
    def do_GET(self):
        if urlsplit(self.path).path == "/qg":
            self.show_control_center()
            return

        super().do_GET()

    def route(self, db, method, path, data):
        if path == ACTIVITY_ROUTE and method == "POST":
            interaction = data.get("interaction")
            if type(interaction) is not bool:
                raise ValueError("Le champ interaction doit être vrai ou faux.")

            db.execute("""
                INSERT INTO health_activity (id, last_seen, last_interaction)
                VALUES (
                    1,
                    CURRENT_TIMESTAMP,
                    CASE WHEN ? THEN CURRENT_TIMESTAMP ELSE NULL END
                )
                ON CONFLICT(id) DO UPDATE SET
                    last_seen = excluded.last_seen,
                    last_interaction = COALESCE(
                        excluded.last_interaction,
                        health_activity.last_interaction
                    )
            """, (interaction,))
            return 200, {"ok": True}

        if path == CHECKINS_ROUTE:
            if method == "GET":
                return 200, {"latest": latest_checkin(db)}

            if method == "POST":
                cursor = db.execute(
                    "INSERT INTO health_checkins DEFAULT VALUES"
                )
                return 201, {"id": cursor.lastrowid}

        if path == MOTION_ROUTE and method == "POST":
            moving = data.get("moving")
            if type(moving) is not bool:
                raise ValueError("Le champ moving doit être vrai ou faux.")

            db.execute("""
                INSERT INTO health_motion
                    (id, last_gps_report, last_motion, moving)
                VALUES (
                    1,
                    CURRENT_TIMESTAMP,
                    CASE WHEN ? THEN CURRENT_TIMESTAMP ELSE NULL END,
                    ?
                )
                ON CONFLICT(id) DO UPDATE SET
                    last_gps_report = excluded.last_gps_report,
                    last_motion = COALESCE(
                        excluded.last_motion,
                        health_motion.last_motion
                    ),
                    moving = excluded.moving
            """, (moving, int(moving)))
            return 200, {"ok": True}

        if path == "/api/health-monitoring" and method == "GET":
            return 200, read_monitoring(db)

        return super().route(db, method, path, data)

    def show_control_center(self):
        with closing(connect()) as db:
            monitoring = read_monitoring(db)

        activity = monitoring["activity"]
        motion = monitoring["motion"]
        checkin = monitoring["checkin"]

        recent_signal = (
            activity is not None
            and 0 <= activity["age_seconds"] <= SIGNAL_TIMEOUT_SECONDS
        )
        recent_motion_report = (
            motion is not None
            and 0 <= motion["age_seconds"] <= SIGNAL_TIMEOUT_SECONDS
        )
        recent_checkin = (
            checkin is not None
            and 0 <= checkin["age_seconds"] < REMINDER_SECONDS
        )

        signal = (
            "Signal récent de l’écran Santé"
            if recent_signal
            else "Aucun signal récent de l’écran Santé"
        )

        if motion is None:
            motion_status = "Aucun relevé GPS reçu"
        elif not recent_motion_report:
            motion_status = "Dernier relevé GPS ancien"
        elif motion["moving"]:
            motion_status = "Déplacement détecté par GPS"
        else:
            motion_status = "Aucun déplacement détecté au dernier relevé"

        confirmation = (
            "Confirmation récente"
            if recent_checkin
            else "Confirmation attendue"
        )

        body = f"""<!doctype html>
<html lang="fr">
<head>
  <meta charset="utf-8">
  <meta name="viewport" content="width=device-width, initial-scale=1">
  <meta http-equiv="refresh" content="15">
  <title>Desert Guardian · Centre de contrôle</title>
  <style>
    body {{
      margin: 0;
      background: #17232f;
      color: #fffaf4;
      font: 1rem system-ui;
    }}
    main {{
      max-width: 38rem;
      margin: 3rem auto;
      padding: 0 1.25rem;
    }}
    section {{
      background: #253747;
      border: 1px solid #547184;
      border-radius: 1.2rem;
      padding: 1.1rem;
      margin: 1rem 0;
    }}
    h2 {{ color: #b6e3fa; font-size: 1.1rem; margin: 0; }}
    small {{ color: #dae5eb; }}
  </style>
</head>
<body>
  <main>
    <h1>Centre de contrôle</h1>

    <section>
      <h2>{signal}</h2>
      <p>Dernier signal : {format_timestamp(activity, "last_seen")}</p>
      <p>Dernière interaction :
        {format_timestamp(activity, "last_interaction")}</p>
    </section>

    <section>
      <h2>{motion_status}</h2>
      <p>Dernier relevé GPS :
        {format_timestamp(motion, "last_gps_report")}</p>
      <p>Dernier déplacement détecté :
        {format_timestamp(motion, "last_motion")}</p>
    </section>

    <section>
      <h2>{confirmation}</h2>
      <p>Dernière confirmation manuelle :
        {format_timestamp(checkin, "recorded_at")}</p>
    </section>

    <small>
      Une interruption peut correspondre à un arrêt du suivi ou à une perte
      de connexion. Le déplacement GPS ne mesure pas la vigilance.
    </small>
  </main>
</body>
</html>""".encode("utf-8")

        self.send_response(200)
        self.send_header("Content-Type", "text/html; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.send_header("Cache-Control", "no-store")
        self.end_headers()
        self.wfile.write(body)


if __name__ == "__main__":
    initialize_health()

    with ThreadingHTTPServer((HOST, PORT), HealthHandler) as server:
        print(f"Desert Guardian · http://{HOST}:{PORT}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("\nServeur arrêté.", flush=True)