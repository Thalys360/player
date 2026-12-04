# Tharlyan Player: como gerar o .ipa de graça (sem Mac)

## 1. Gerar o .ipa no GitHub
1. Crie uma conta grátis em github.com.
2. Clique em **New repository**, dê o nome `TharlyanPlayer` e marque **Public** (no público o Mac na nuvem é grátis e ilimitado; no privado a cota mensal é pequena).
3. Na página do repositório, clique em **uploading an existing file**.
4. Extraia este .zip e arraste **todo o conteúdo** da pasta (incluindo as pastas `.github` e `Sources`, e o arquivo `project.yml`) para a página. Clique em **Commit changes**.
5. Abra a aba **Actions**. O build "Build IPA" começa sozinho (leva de 5 a 10 minutos). Se não começar, clique em **Build IPA > Run workflow**.
6. Quando ficar verde, clique no build e, em **Artifacts**, baixe **TharlyanPlayer-ipa**. Dentro do zip está o `TharlyanPlayer.ipa`.

Se o build ficar vermelho, abra o build, copie o erro (ou tire print) e mande para mim que eu corrijo.

## 2. Instalar no iPhone (no PC com Windows)
1. Instale o iTunes e o iCloud baixados do site da Apple (não da Microsoft Store).
2. Instale o **Sideloadly** (sideloadly.io).
3. Conecte o iPhone por cabo, abra o Sideloadly, arraste o `.ipa`, digite seu Apple ID e clique em **Start**.
4. No iPhone: **Ajustes > Privacidade e Segurança > Modo Desenvolvedor** (ligar e reiniciar).
5. **Ajustes > Geral > VPN e Gerenciamento de Dispositivo**: confie no seu Apple ID.

Com Apple ID gratuito o app expira em **7 dias**. É só repetir o passo 2 (os dados do app ficam).

## 3. Usar
- Toque em **ARQUIVOS > + > Adicionar pasta / pendrive** e escolha a pasta com suas músicas (pode ser a do pendrive pelo app Arquivos).
- Formatos: MP3, M4A, AAC, WAV, AIFF, FLAC, CAF. (OGG não é suportado pelo iPhone.)
- Segure o dedo sobre uma música para favoritar ou adicionar a uma playlist.
