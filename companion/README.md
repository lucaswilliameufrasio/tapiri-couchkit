# Couchkit Remote

App companion (Flutter, Android e iOS) para os apps do tapiri-couchkit que rodam na TV: FireHome, PhoneBro, StickHub, PhoneCast, StickClock e HomeCam. Validação em iPhone físico pendente.

## Como funciona
1. Na TV, abra um app e aperte MENU para ver o QR code (com `?k=token`).
2. No companion, **Adicionar** e escaneie o QR (ou cole o endereço). O app descobre qual app da TV é pelo `<title>` da página e guarda o token no Keychain/Keystore.
3. Se a TV reiniciar um app em outra porta, o companion varre a faixa de portas do app e se reconecta sozinho.

Telas: navegador com touchpad e teclado (PhoneBro), apps/RAM/instalar APK (StickHub), enviar link/foto/vídeo e controlar a reprodução (PhoneCast), cidade e lista (StickClock) e endereço do go2rtc (HomeCam).

## Desenvolvimento
- No Android, use **Compartilhar → Couchkit** para escolher uma TV pareada e enviar um link ao PhoneBro ou uma foto ao PhoneCast.
- Em **FireHome → Perfis salvos neste celular**, salve o layout atual com um nome e toque em um perfil para aplicá-lo à mesma TV. Os perfis guardam a configuração; a imagem de papel de parede continua na TV.
- Em **Backup e restauração**, as configurações não entregues ficam no cofre do celular. Ligue a TV e toque em **Reenviar configurações pendentes**.

### Compilar e testar
Flutter 3.47.8 via FVM (`.fvmrc`).
```
fvm install            # uma vez
make get
make check             # formata, analisa e testa
make apk               # build/app/outputs/flutter-apk/app-release.apk
```
O build de iOS precisa de macOS/Xcode: `fvm flutter build ios`.

## Estrutura
```
lib/core/      logger, injeção de dependências, rotas, cliente HTTP da TV
lib/data/      modelos, armazenamento seguro, repositório e serviços por app
lib/features/  telas (home, add, phonebro, hub, cast, clock, cam)
```
Fluxo: tela → serviço/repositório → `TvClient`. As telas não chamam HTTP diretamente.

## Limites
- Só HTTP na rede local; o token é a única barreira. Não exponha as portas à internet.
- No iOS é preciso aceitar a permissão de rede local na primeira vez.
