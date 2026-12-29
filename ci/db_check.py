import sqlite3, sys

path = sys.argv[1]
mode = sys.argv[2]
c = sqlite3.connect(path)

if mode == "insert":
    ver = c.execute("PRAGMA user_version").fetchone()[0]
    cols = [r[1] for r in c.execute("PRAGMA table_info(tasks)")]
    print("user_version_before", ver)
    print("cols_before", cols)
    for i in range(1, 6):
        # UpgradeTest2 بموعد بكرة — عشان مسار التكرار يبقى قابل للاختبار
        due = int((__import__("time").time() + 86400) * 1000) if i == 2 else 0
        c.execute(
            "INSERT INTO tasks (title,notes,due,priority,status,category,parent) VALUES (?,?,?,?,?,?,?)",
            ("UpgradeTest%d" % i, "", due, "medium", "new", "", ""),
        )
    c.commit()
    print("tasks_after_insert", c.execute("SELECT count(*) FROM tasks").fetchone()[0])
    c.close()
    sys.exit(0)

if mode == "check":
    ver = c.execute("PRAGMA user_version").fetchone()[0]
    cols = [r[1] for r in c.execute("PRAGMA table_info(tasks)")]
    total = c.execute("SELECT count(*) FROM tasks").fetchone()[0]
    kept = c.execute("SELECT count(*) FROM tasks WHERE title LIKE 'UpgradeTest%'").fetchone()[0]
    print("user_version_after", ver)
    print("cols_after", cols)
    print("tasks_total", total)
    print("upgrade_test_rows_kept", kept)
    ok = ver >= 5 and "repeat" in cols and kept >= 5
    print("UPGRADE_RESULT", "PASS" if ok else "FAIL")
    c.close()
    sys.exit(0 if ok else 1)


if mode == "recurring":
    rows = c.execute("SELECT title,status,repeat,due FROM tasks WHERE title LIKE 'UpgradeTest%' ORDER BY id").fetchall()
    for r in rows:
        print("row", r)
    done = c.execute("SELECT count(*) FROM tasks WHERE title='UpgradeTest2' AND status='done'").fetchone()[0]
    fresh = c.execute("SELECT count(*) FROM tasks WHERE title='UpgradeTest2' AND status='new' AND repeat='daily'").fetchone()[0]
    print("recurring_done_row", done, "recurring_next_row", fresh)
    print("RECUR_RESULT", "PASS" if done >= 1 and fresh >= 1 else "FAIL")
    c.close()
    sys.exit(0 if done >= 1 and fresh >= 1 else 1)

print("unknown mode", mode)
sys.exit(2)
