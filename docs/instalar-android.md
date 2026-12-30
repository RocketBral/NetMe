# Instalar o NetMe no Android

[English version](install-android.md)

Os arquivos estão em [Releases](https://github.com/RocketBral/NetMe/releases/latest). Servem para aparelhos de 64 bits (arm64).

| Arquivo | Como instalar | O que muda |
|---|---|---|
| `NetMe-VERSÃO.apk` | Direto no aparelho | Vem sem a detecção automática |
| `NetMe-VERSÃO-com-deteccao.apk` | Pelo cabo, com um PC | Completo: registra sozinho o que você assiste em outros apps |

O segundo precisa do cabo porque a detecção usa o acesso a notificações, e o Google Play Protect [bloqueia a instalação por arquivo](https://developers.google.com/android/play-protect/warning-dev-guidance) de apps que pedem esse acesso.

Os dois atualizam por cima de versões anteriores, sem apagar dados. Se você já usa o completo, não instale o outro por cima: ele tira a detecção.

## Direto no aparelho

1. No aparelho, baixe o `NetMe-VERSÃO.apk` e abra o arquivo.
2. Se o Android pedir, permita a instalação por essa fonte.
3. Toque em **Instalar**.

## Pelo cabo, com um PC Windows

### 1. Prepare o PC (só na primeira vez)

1. Baixe o [Platform-Tools para Windows](https://developer.android.com/tools/releases/platform-tools), do Google.
2. Clique no arquivo baixado com o botão direito, escolha **Extrair tudo** e use a pasta `C:\`. Ao terminar, deve existir a pasta `C:\platform-tools`, com o arquivo `adb.exe` dentro.
3. Baixe também o `NetMe-VERSÃO-com-deteccao.apk` e deixe na pasta **Downloads** do PC.

### 2. Prepare o aparelho (só na primeira vez)

1. Abra **Configurações > Sobre o telefone** (ou **Sobre o tablet**) **> Informações do software**.
2. Toque 7 vezes em **Número de compilação**, até aparecer que o modo de desenvolvedor foi ativado.
3. Volte para Configurações, abra **Opções do desenvolvedor** e ligue a **Depuração USB**.

Esses nomes são dos aparelhos Samsung. Em outras marcas, o caminho pode mudar.

### 3. Conecte

1. Ligue o aparelho ao PC com um cabo USB. Deixe só um aparelho conectado.
2. Desbloqueie a tela e toque em **Permitir** no aviso de depuração USB.

### 4. Veja se o PC reconhece o aparelho

1. No PC, aperte a tecla **Windows**, digite `powershell` e aperte **Enter**. Abre uma janela de texto.
2. Copie a linha abaixo, cole nessa janela com **Ctrl+V** e aperte **Enter**:

   ```powershell
   C:\platform-tools\adb.exe devices
   ```

3. A resposta aparece na mesma janela, logo abaixo. Deve ser parecida com esta, com o código do seu aparelho:

   ```text
   List of devices attached
   ABC123XYZ       device
   ```

A palavra `device` ao lado do código quer dizer que está tudo certo.

### 5. Instale

1. Na mesma janela, cole esta linha, trocando `VERSÃO` pelo número que está no nome do arquivo, e aperte **Enter**:

   ```powershell
   C:\platform-tools\adb.exe install -r "$HOME\Downloads\NetMe-VERSÃO-com-deteccao.apk"
   ```

2. Espere, sem tirar o cabo. Não é preciso abrir nenhum arquivo no aparelho.
3. Quando aparecer `Success`, o NetMe está instalado.

### 6. Ligue a detecção

1. No aparelho, abra o NetMe e vá em **Ajustes > Preferências**.
2. Ligue **Detectar automaticamente** e toque em **Liberar**.
3. Na tela do Android que abrir, ative o NetMe.

Pronto. Pode tirar o cabo e desligar a **Depuração USB**.

## Se algo der errado

| O que aparece | O que fazer |
|---|---|
| `unauthorized` ao lado do código | Desbloqueie o aparelho, toque em **Permitir** no aviso e repita o passo 4 |
| Nenhum código na lista | Troque o cabo ou a porta USB (alguns cabos só carregam) e confira a Depuração USB |
| `more than one device/emulator` | Deixe só um aparelho conectado |
| `adb.exe` não é reconhecido | Confira se a pasta é mesmo `C:\platform-tools` |
| `failed to stat` ou `No such file` | Confira o nome do arquivo e se ele está em **Downloads** |
| `INSTALL_FAILED_UPDATE_INCOMPATIBLE` | O NetMe instalado veio de outra compilação. Faça um backup em **Ajustes > Backup e sincronização**, guarde-o fora do aparelho, desinstale e instale de novo |
