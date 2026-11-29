# /// script
# requires-python = ">=3.10"
# dependencies = ["msmart-ng==2026.11.1"]
# ///
"""Primeiro teste do HomeDeck com o ar real; sem descoberta nem conta cloud."""
import argparse
import asyncio
import ipaddress
import logging
import os
import sys

from msmart.device import AirConditioner


class ProbeError(Exception):
    """Erro de validação sem informações de autenticação."""


async def read_device(args):
    device = AirConditioner(str(args.host), args.id, 6444)
    token, key = os.getenv("MIDEA_TOKEN"), os.getenv("MIDEA_KEY")
    if bool(token) != bool(key):
        raise ProbeError("Para V3, defina MIDEA_TOKEN e MIDEA_KEY juntos.")
    if token:
        await device.authenticate(token, key)
    await device.refresh()
    if not device.online:
        raise ProbeError("O aparelho não respondeu à leitura.")
    return device


async def probe(args):
    device = await read_device(args)
    print(f"Ligado: {device.power_state}; ambiente: {device.indoor_temperature} °C; "
          f"ajuste: {device.target_temperature} °C.")
    if args.temperature is None:
        return
    await device.get_capabilities()
    if not device.min_target_temperature <= args.temperature <= device.max_target_temperature:
        raise ProbeError("Temperatura fora da faixa informada pelo aparelho.")
    if device.target_temperature == args.temperature:
        print("O aparelho já está nessa temperatura. Nenhum comando enviado.")
        return
    device.target_temperature = args.temperature
    await device.apply()
    # Não confirme pelo valor atribuído ao objeto que enviou o comando.
    actual = await read_device(args)
    if actual.target_temperature != args.temperature:
        raise ProbeError("O aparelho não confirmou a nova temperatura.")
    print(f"Confirmado pelo aparelho: {actual.target_temperature} °C.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("host", type=ipaddress.IPv4Address, help="IP local do ar")
    parser.add_argument("--id", required=True, type=int, help="ID numérico do aparelho")
    parser.add_argument("--temperature", type=int, help="alterar o ajuste em °C")
    args = parser.parse_args()
    logging.getLogger("msmart").setLevel(logging.CRITICAL)
    try:
        asyncio.run(asyncio.wait_for(probe(args), timeout=45))
    except ProbeError as error:
        print(error, file=sys.stderr)
        return 1
    except Exception:
        print("Falha de comunicação. Confira a rota TCP 6444 e as credenciais locais.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
