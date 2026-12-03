import os
import re
from contextlib import closing
from datetime import datetime, timedelta, timezone
from http.server import ThreadingHTTPServer

from navigation_server import NavigationHandler, initialize_navigation
from server import connect, label

HOST = os.environ.get("HOST", "127.0.0.1")
PORT = int(os.environ.get("PORT", "8000"))
MISSION_TIMEZONE = timezone(timedelta(hours=2))

TASK_ROUTE = re.compile(r"/api/tasks/([1-9][0-9]{0,17})")
SCHEDULE_ROUTE = re.compile(r"/api/tasks/([1-9][0-9]{0,17})/schedule")
TIME_FORMAT = re.compile(r"(?:[01][0-9]|2[0-3]):[0-5][0-9]")


def initialize_tasks():
    initialize_navigation()

    with closing(connect()) as db, db:
        db.executescript("""
            CREATE TABLE IF NOT EXISTS task_schedules (
                task_id INTEGER PRIMARY KEY,
                due_time TEXT,
                daily INTEGER NOT NULL CHECK (daily IN (0, 1)),
                start_day TEXT NOT NULL
            );

            CREATE TABLE IF NOT EXISTS daily_task_completions (
                task_id INTEGER NOT NULL,
                mission_day TEXT NOT NULL,
                completed_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
                PRIMARY KEY (task_id, mission_day)
            );
        """)


def mission_day():
    return datetime.now(MISSION_TIMEZONE).date().isoformat()


def read_schedule(data):
    due_time = data.get("due_time")
    daily = data.get("daily", False)

    if type(daily) is not bool:
        raise ValueError("Le champ daily doit être vrai ou faux.")

    if due_time is not None and (
        not isinstance(due_time, str) or not TIME_FORMAT.fullmatch(due_time)
    ):
        raise ValueError("Saisis une heure au format HH:MM.")

    if daily and due_time is None:
        raise ValueError("Choisis une heure pour une tâche quotidienne.")

    return due_time, daily


def save_schedule(db, task_id, due_time, daily, day):
    if due_time is None:
        db.execute("DELETE FROM task_schedules WHERE task_id = ?", (task_id,))
        return

    db.execute("""
        INSERT INTO task_schedules (task_id, due_time, daily, start_day)
        VALUES (?, ?, ?, ?)
        ON CONFLICT(task_id) DO UPDATE SET
            due_time = excluded.due_time,
            daily = excluded.daily,
            start_day = CASE
                WHEN task_schedules.daily = excluded.daily
                THEN task_schedules.start_day
                ELSE excluded.start_day
            END
    """, (task_id, due_time, int(daily), day))


def save_daily_completion(db, task_id, day, done):
    if done:
        db.execute("""
            INSERT OR IGNORE INTO daily_task_completions (task_id, mission_day)
            VALUES (?, ?)
        """, (task_id, day))
    else:
        db.execute("""
            DELETE FROM daily_task_completions
            WHERE task_id = ? AND mission_day = ?
        """, (task_id, day))


def refresh_daily_status(db, day):
    # Accueil, Mission et Assistant lisent déjà preparation_tasks.done.
    db.execute("""
        WITH current_status AS (
            SELECT schedule.task_id,
                   CASE WHEN EXISTS (
                       SELECT 1
                       FROM daily_task_completions AS completion
                       WHERE completion.task_id = schedule.task_id
                         AND completion.mission_day = ?
                   ) THEN 1 ELSE 0 END AS done
            FROM task_schedules AS schedule
            WHERE schedule.daily = 1
        )
        UPDATE preparation_tasks AS task
        SET done = current_status.done
        FROM current_status
        WHERE task.id = current_status.task_id
          AND task.done <> current_status.done
    """, (day,))


class TasksHandler(NavigationHandler):
    def route(self, db, method, path, data):
        schedule_match = SCHEDULE_ROUTE.fullmatch(path)
        task_match = TASK_ROUTE.fullmatch(path)

        if method == "POST" and path == "/api/tasks":
            return self.create_task(db, data)

        if method == "PUT" and schedule_match:
            return self.change_schedule(db, int(schedule_match[1]), data)

        if method == "PUT" and task_match:
            return self.change_completion(db, int(task_match[1]), data)

        if method == "GET" and path == "/api/dashboard":
            db.execute("BEGIN IMMEDIATE")
            day = mission_day()
            refresh_daily_status(db, day)
            status, payload = super().route(db, method, path, data)

            if status == 200:
                schedules = {
                    row["task_id"]: dict(row)
                    for row in db.execute("""
                        SELECT task_id, due_time, daily, start_day
                        FROM task_schedules
                    """)
                }

                for task in payload["tasks"]:
                    schedule = schedules.get(task["id"])
                    task["due_time"] = schedule["due_time"] if schedule else None
                    task["daily"] = bool(schedule and schedule["daily"])
                    task["due_day"] = (
                        day if task["daily"] else schedule["start_day"]
                    ) if schedule else None

                payload["mission_day"] = day

            return status, payload

        if method == "GET" and path == "/api/assistant":
            # Le gestionnaire Assistant ouvre lui-même sa transaction de lecture.
            with closing(connect()) as schedule_db, schedule_db:
                schedule_db.execute("BEGIN IMMEDIATE")
                refresh_daily_status(schedule_db, mission_day())

        if method == "POST" and path == "/api/assistant/reviews":
            # Même remise à jour avant de produire un bilan Assistant.
            with closing(connect()) as schedule_db, schedule_db:
                schedule_db.execute("BEGIN IMMEDIATE")
                refresh_daily_status(schedule_db, mission_day())

        return super().route(db, method, path, data)

    def create_task(self, db, data):
        name = label(data, "label")
        done = data.get("done", False)
        if type(done) is not bool:
            raise ValueError("Le champ done doit être vrai ou faux.")

        due_time, daily = read_schedule(data)
        db.execute("BEGIN IMMEDIATE")
        day = mission_day()

        next_id = db.execute("""
            SELECT MAX(COALESCE(MAX(id), 4) + 1, 5)
            FROM preparation_tasks
        """).fetchone()[0]

        db.execute("""
            INSERT INTO preparation_tasks (id, label, done)
            VALUES (?, ?, ?)
        """, (next_id, name, int(done)))

        save_schedule(db, next_id, due_time, daily, day)
        if daily and done:
            save_daily_completion(db, next_id, day, True)

        return 201, {"id": next_id, "done": done}

    def change_schedule(self, db, task_id, data):
        due_time, daily = read_schedule(data)
        db.execute("BEGIN IMMEDIATE")
        day = mission_day()
        refresh_daily_status(db, day)

        task = db.execute(
            "SELECT done FROM preparation_tasks WHERE id = ?", (task_id,)
        ).fetchone()
        if task is None:
            return 404, {"error": "Tâche introuvable."}

        save_schedule(db, task_id, due_time, daily, day)
        if daily:
            save_daily_completion(db, task_id, day, bool(task["done"]))

        return 200, {"ok": True}

    def change_completion(self, db, task_id, data):
        done = data.get("done")
        if type(done) is not bool:
            raise ValueError("Une valeur vraie ou fausse est attendue.")

        db.execute("BEGIN IMMEDIATE")
        day = mission_day()
        viewed_day = data.get("mission_day")

        schedule = db.execute(
            "SELECT daily FROM task_schedules WHERE task_id = ?", (task_id,)
        ).fetchone()

        if schedule and schedule["daily"] and viewed_day not in (None, day):
            return 409, {"error": "Le jour de mission a changé. Actualise la liste."}

        status, payload = super().route(
            db, "PUT", f"/api/tasks/{task_id}", {"done": done}
        )
        if status == 200 and schedule and schedule["daily"]:
            save_daily_completion(db, task_id, day, done)

        return status, payload


if __name__ == "__main__":
    initialize_tasks()

    with ThreadingHTTPServer((HOST, PORT), TasksHandler) as server:
        print(f"Desert Guardian · http://{HOST}:{PORT}", flush=True)
        try:
            server.serve_forever()
        except KeyboardInterrupt:
            print("\nServeur arrêté.", flush=True)