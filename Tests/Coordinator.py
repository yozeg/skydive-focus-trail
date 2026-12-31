"""Offline protocol checks. No API calls and no access to a real board."""
import asyncio
import json
from pathlib import Path
import sys
import unittest
from unittest.mock import AsyncMock

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import coordinator as c


def reply(a="", jobs=()):
    return c.answer(json.dumps(dict(a=a, ops=[], jobs=list(jobs))))


class Fixture:
    def __init__(self):
        self.turns = []
        self.profile = c.available_profiles([{"model":"gpt-6.3-astra"}])["deep"]
        self.parallel = self.peak = 0
        self.started = asyncio.Event()

    async def turn(self, packet, progress, prepared=None, *, profile):
        assert profile == self.profile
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
    async def test_profiles(self):
        s = c.Server("", "")
        s.start = AsyncMock(return_value=dict(features=dict.fromkeys(c.FEATURES_OFF, False), web_search="disabled"))
        sol, astra = {"model":"gpt-6.2-sol"}, {"model":"gpt-6.3-astra"}
        s.call = AsyncMock(return_value={"data":[astra, sol]})
        await s.boot()
        self.assertEqual(c.identity(s.profile_for({})), dict(profile="standard", model=sol["model"], tier="standard"))
        deep = s.profile_for({"profile":"deep"})
        self.assertEqual((deep["effort"], c.model_options(deep)), ("medium", astra))
        for name in ("fast", "other", None):
            with self.assertRaisesRegex(c.Fault, "tier"):
                s.profile_for({"profile":name})
        sol["serviceTiers"] = astra["serviceTiers"] = [{"id":"ultrafast"}]
        await s.boot()
        self.assertEqual((s.default["id"], s.profiles["deep"]["tier"]), ("fast", "ultrafast"))
        for wrong in (sol, dict(astra, serviceTier="ultrafast")):
            s.call = AsyncMock(return_value=wrong)
            with self.assertRaisesRegex(c.Fault, "tier"):
                await s.prepare(s.default)
        s.call = AsyncMock(return_value={"data":[]})
        with self.assertRaisesRegex(c.Fault, "tier"):
            await s.boot()

    async def test_steer(self):
        s, started = c.Server("", ""), asyncio.Event()
        async def call(method, **params):
            if method == "turn/start":
                started.set()
                return dict(turn={"id":"T"}, model="gpt-6.2-sol")
            self.assertEqual((method, params), ("turn/steer", dict(threadId="warm", expectedTurnId="T",
                                                                  input=[dict(type="text", text="shorter")])))
            s.channels["warm"].put_nowait(("turn/completed", {"turn":{"id":"T", "status":"completed"}}))
        s.call = call
        task = asyncio.create_task(s.turn({"role":"coordinator"}, lambda _:None, "warm", profile=c.PROFILES["standard"]))
        await asyncio.wait_for(started.wait(), 1)
        for text in (" ", "é"*2001):
            with self.assertRaisesRegex(c.Fault, "steer_failed"):
                await s.steer(text)
        message = dict(type="agentMessage", text=c.pack(reply("ok")))
        s.channels["warm"].put_nowait(("item/completed", dict(turnId="T", item=message)))
        await s.steer("shorter")
        self.assertEqual(await asyncio.wait_for(task, 1), reply("ok"))
        with self.assertRaisesRegex(c.Fault, "steer_failed"):
            await s.steer("late")

    async def test_direct(self):
        s, updates = Fixture(), []
        result, count = await c.coordinate(s, {"q":"go","id":"1"}, "warm", lambda *m: updates.append(m), profile=s.profile)
        self.assertEqual((result["a"], count, len(updates)), ("done", 0, 1))
        self.assertEqual(s.turns, [{"q":"go","role":"coordinator","fan":0}])

    async def test_workers(self):
        s = Fixture()
        result, count = await c.coordinate(s, {"q":"go","fan":2,"context":"sample"}, None, lambda *_:None, profile=s.profile)
        self.assertEqual((result["a"],count,len(s.turns),s.peak),("AB",2,4,2))
        self.assertTrue(all(p["fan"] == 0 and p["context"] == "sample" for p in s.turns[1:]))

    async def test_stop(self):
        s = Fixture()
        t = asyncio.create_task(c.coordinate(s, {"q":"go","fan":2}, None, lambda *_:None, profile=s.profile))
        await asyncio.wait_for(s.started.wait(), 1)
        t.cancel()
        with self.assertRaises(asyncio.CancelledError):
            await t
        self.assertEqual((s.parallel,len(s.turns)), (0,3))

    async def test_budget(self):
        for fan in (-1,1,3,True,"1"):
            s = Fixture()
            with self.assertRaisesRegex(c.Fault, "budget"):
                await c.coordinate(s, {"q":"go","fan":fan}, None, lambda *_:None, profile=s.profile)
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
