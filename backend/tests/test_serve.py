import logging

from app import serve


async def test_a_failed_medicine_list_does_not_stop_the_start(monkeypatch, caplog):
    async def broken(_factory):
        raise RuntimeError("private detail")

    monkeypatch.setattr(serve, "seed_medicines", broken)
    with caplog.at_level(logging.ERROR):
        await serve._load_medicines()
    assert "search will be empty" in caplog.text
    assert "private detail" not in caplog.text


def test_a_failed_migration_stops_the_start(monkeypatch):
    started = []

    def broken(*_args):
        raise RuntimeError("migration failed")

    monkeypatch.setattr(serve.command, "upgrade", broken)
    monkeypatch.setattr(serve.uvicorn, "run", lambda *a, **k: started.append(a))
    try:
        serve.main()
    except RuntimeError:
        pass
    assert started == []
