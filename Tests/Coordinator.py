"""Offline protocol checks. No API calls and no access to a real board."""
import asyncio
import json
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import coordinator as c


def reply(a="", jobs=()):
    return c.answer(json.dumps(dict(a=a, ops=[], jobs=list(jobs))))


class Fixture:
    def __init__(self):
        self.turns = []
        self.parallel = self.peak = 0
        self.started = asyncio.Event()

    async def turn(self, packet, progress, prepared=None):
        self.turns.append(packet)
        if packet["role"] == "coordinator":
            for i in range(100):
                progress(str(i))
            return reply("done") if not packet["fan"] else reply(jobs=["A","B"])
        if packet["role"] == "worker":
            self.parallel += 1
            self.peak = max(self.peak, self.parallel)
            if self.parallel == 2:
                self.started.set()
            try:
                await asyncio.sleep(0.02)
                return reply(packet["subquestion"])
            finally:
                self.parallel -= 1
        return reply("".join(x["a"] for x in packet["answers"]))


class TestCoordinator(unittest.IsolatedAsyncioTestCase):
    async def test_direct(self):
        s, updates = Fixture(), []
        result, count = await c.coordinate(s, {"q":"go","id":"1"}, "warm", lambda *m: updates.append(m))
        self.assertEqual((result["a"], count, len(updates)), ("done", 0, 1))
        self.assertEqual(s.turns, [{"q":"go","role":"coordinator","fan":0}])

    async def test_workers(self):
        s = Fixture()
        result, count = await c.coordinate(s, {"q":"go","fan":2,"context":"sample"}, None, lambda *_:None)
        self.assertEqual((result["a"],count,len(s.turns),s.peak),("AB",2,4,2))
        self.assertTrue(all(p["fan"] == 0 and p["context"] == "sample" for p in s.turns[1:]))

    async def test_stop(self):
        s = Fixture()
        t = asyncio.create_task(c.coordinate(s, {"q":"go","fan":2}, None, lambda *_:None))
        await asyncio.wait_for(s.started.wait(), 1)
        t.cancel()
        with self.assertRaises(asyncio.CancelledError):
            await t
        self.assertEqual((s.parallel,len(s.turns)), (0,3))

    async def test_budget(self):
        for fan in (-1,1,3,True,"1"):
            s = Fixture()
            with self.assertRaisesRegex(c.Fault, "budget"):
                await c.coordinate(s, {"q":"go","fan":fan}, None, lambda *_:None)
            self.assertLessEqual(len(s.turns), 1)

    def test_output(self):
        for value in ([],{},{"a":"","ops":"! X","jobs":[]},{"a":2,"ops":[],"jobs":[]},
                      {"a":"foo","ops":[],"jobs":["X","Y","Z"]},{"a":"x","ops":[],"jobs":[],"exec":"exit"}):
            with self.assertRaisesRegex(c.Fault, "format"):
                c.answer(json.dumps(value))
        self.assertEqual(c.classify("401 private account"),"sign_in")
        self.assertEqual(c.classify("429 private tenant"),"limit")


if __name__ == "__main__":
    unittest.main()
