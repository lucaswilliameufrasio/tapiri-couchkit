# Couchkit Remote

App companion (Flutter, Android e iOS) para os apps do tapiri-couchkit que rodam na TV: FireHome, PhoneBro, StickHub, PhoneCast, StickClock e HomeCam. Validação em iPhone físico pendente.

## Como funciona
1. Na TV, abra um app e aperte MENU para ver o QR code (com `?k=token`).
2. No companion, **Adicionar** e escaneie o QR (ou cole o endereço). O app descobre qual app da TV é pelo `<title>` da página e guarda o token no Keychain/Keystore.
3. Se a TV reiniciar um app em outra porta, o companion varre a faixa de portas do app e se reconecta sozinho.

Telas: navegador com touchpad e teclado (PhoneBro), apps/RAM/instalar APK (StickHub), enviar link/foto/vídeo e controlar a reprodução (PhoneCast), cidade e lista (StickClock) e endereço do go2rtc (HomeCam).

## Desenvolvimento
- Em **Compartilhar → Couchkit**, escolha uma TV com PhoneCast pareado para enviar uma foto, vídeo ou link. No Android, links também podem abrir no PhoneBro.
- Em **Início → Testar conexão**, o Couchkit testa os apps cadastrados na TV selecionada e a autorização ADB. A falta de ADB não impede usar apps que respondem pelo Wi-Fi.
- Depois de uma instalação parcial, **Tentar novamente só os apps que falharam** mantém a mesma TV e não reenvia os APKs que já foram instalados.
- Em **FireHome → Perfis salvos neste celular**, salve o layout atual com um nome e toque em um perfil para aplicá-lo à mesma TV. Os perfis guardam a configuração; a imagem de papel de parede continua na TV.
- Em **Backup e restauração**, confira a cobertura por TV após salvar. Ao restaurar, desmarque os itens que não quer alterar. Exemplo: deixe apenas **Sala · FireHome**. As configurações que não chegarem ficam no cofre do celular. Ligue a TV e toque em **Reenviar configurações pendentes**.

### Compilar e testar
Flutter 3.47.8 via FVM (`.fvmrc`).
```
fvm install            # uma vez
make get
make check             # formata, analisa e testa
make apk               # build/app/outputs/flutter-apk/app-release.apk
```
O build de iOS precisa de macOS/Xcode: `fvm flutter build ios`.

### Validação em iPhone físico (pendente)
No Xcode, assine o Runner e a extensão `PhoneCastShare` com a mesma equipe. O perfil da extensão deve permitir o grupo Keychain do Runner para ler o pareamento já salvo. Com iPhone e TV na mesma rede:

1. Em **Adicionar**, leia o QR e permita câmera e rede local. Confirme que aparece o nome do app da TV.
2. Abra **Testar conexão** e envie um comando pelo controle; confira o efeito na TV.
3. Pelo Fotos e pelo Safari, compartilhe uma foto, um vídeo e um link com **Couchkit**. Escolha a TV pelo nome e confira a reprodução no PhoneCast.
4. Exporte um `.ckbk` para Arquivos. Altere um ajuste do FireHome, restaure só o FireHome dessa TV e confira o ajuste na tela da TV. Cancele uma segunda seleção de arquivo e confira que não aparece mensagem de sucesso.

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
