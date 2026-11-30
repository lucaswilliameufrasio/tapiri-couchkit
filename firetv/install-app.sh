#!/bin/bash
[ -f "$(dirname "$0")/../.env" ] && . "$(dirname "$0")/../.env"
# uso: firetv/install-app.sh app.apk [outro.apk ...]   (defina STICK=ip:5555)
# Instala ou atualiza apps de fora da loja mantendo o ícone no launcher oficial da Amazon.
# Com "adb install -r" o Appstore da Amazon não atualiza o registro do app e o tile fica
# genérico ("cannot update entry for package"). Desinstalar com -k (mantém dados) e instalar
# de novo recria o registro, sem perder tokens, favoritos nem configurações.
set -euo pipefail
A="adb -s ${STICK:?defina STICK=ip:5555}"
AAPT2=$(ls -d "${ANDROID_HOME:-$HOME/Android/Sdk}"/build-tools/*/aapt2 2>/dev/null | sort -V | tail -1)
[ -n "$AAPT2" ] || { echo "aapt2 não encontrado (defina ANDROID_HOME)"; exit 1; }
for apk in "$@"; do
  pkg=$("$AAPT2" dump packagename "$apk")
  [[ $pkg =~ ^[a-zA-Z0-9_]+(\.[a-zA-Z0-9_]+)*$ ]] || { echo "Nome de pacote inválido" >&2; exit 1; }
  if $A shell pm list packages "$pkg" | grep -q "package:$pkg\$"; then
    # O Package Manager valida assinatura, versão e compatibilidade sem
    # remover a instalação anterior se a atualização for recusada.
    if ! $A install -r "$apk"; then
      echo "Falha ao instalar $pkg. A instalação anterior foi mantida." >&2
      exit 1
    fi
    # Deixe uma cópia já validada na TV para que uma queda da conexão ADB
    # entre a remoção e a instalação não interrompa a recuperação do ícone.
    remote=$($A shell mktemp /data/local/tmp/couchkit.XXXXXXXX | tr -d '\r')
    [[ $remote =~ ^/data/local/tmp/couchkit\.[[:alnum:]]+$ ]] || exit 1
    $A push "$apk" "$remote"
    $A shell "pm uninstall -k '$pkg' && pm install '$remote' && rm -f '$remote'" || {
      if $A install -r "$apk"; then
        $A shell rm -f "$remote"
      else
        echo "Para concluir a instalação: adb -s $STICK shell pm install $remote" >&2
        exit 1
      fi
    }
    continue
  fi
  if ! $A install "$apk"; then
    printf 'Falha ao instalar %s. Para reutilizar os dados retidos, instale um APK compatível de mesma assinatura: adb -s %q install %q\n' "$pkg" "$STICK" "$apk" >&2
    exit 1
  fi
done
