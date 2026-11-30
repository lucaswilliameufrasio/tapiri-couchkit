"""Contrato do primeiro marco HomeDeck, sem comandos em aparelhos reais."""
import argparse
import unittest
from unittest.mock import AsyncMock, patch

import midea_probe


class TemperatureProbe(unittest.IsolatedAsyncioTestCase):
    def setUp(self):
        self.args = argparse.Namespace(temperature=24)
        self.device = AsyncMock(
            power_state=True, indoor_temperature=26, target_temperature=22,
            min_target_temperature=16, max_target_temperature=30,
        )

    async def test_read_only_never_writes(self):
        self.args.temperature = None
        with patch.object(midea_probe, "read_device", return_value=self.device):
            await midea_probe.probe(self.args)
        self.device.apply.assert_not_awaited()

    async def test_requires_independent_confirmation(self):
        for reading in (22, 24):
            with self.subTest(reading=reading):
                self.device.target_temperature = 22
                confirmed = AsyncMock(target_temperature=reading)
                with patch.object(midea_probe, "read_device",
                                  side_effect=[self.device, confirmed]) as read:
                    if reading == 24:
                        await midea_probe.probe(self.args)
                    else:
                        with self.assertRaises(midea_probe.ProbeError):
                            await midea_probe.probe(self.args)
                    self.assertEqual(read.await_count, 2)
                    self.assertEqual(self.device.target_temperature, 24)
                    self.device.apply.assert_awaited_once()
                    self.device.apply.reset_mock()
