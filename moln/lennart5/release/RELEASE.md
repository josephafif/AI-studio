## Lennart 5.0

Bygger på **LFM2.5-2.6B** från Liquid AI, i SC117:s ocensurerade version
([SC117/LFM2.5-2.6B-Uncensored](https://huggingface.co/SC117/LFM2.5-2.6B-Uncensored)).
Konverterad till Lennarts format (int8, en skala per 64 vikter) men **inte tränad än**.
Modellen resonerar innan den svarar; nivån *Snabb* svarar direkt.

### Installera
1. Ladda ner **båda** filerna `lennart-5-0.del1av2.lennart` och `lennart-5-0.del2av2.lennart`.
2. Kräver Lennart-appen **1.12.1** eller senare.
3. I appen: **Lägg till modell från fil** → markera båda filerna på en gång
   (på datorn räcker det att välja en – den andra hittas i samma mapp).

Appen sätter ihop delarna och kontrollerar storleken. Det behövs runt 6 GB ledigt
lagringsutrymme under importen och runt 3,5 GB ledigt minne när modellen körs.

### Licens
LFM Open License v1.0 – se `LICENS-LFM.txt`, som också beskriver vad som är ändrat.
Kontrollsummor finns i `SHA256SUMS.txt`.
