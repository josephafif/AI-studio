# Lennart-modeller

Modellpaket för Lennart-appen, byggda med GitHub Actions och publicerade som releaser.

- **Lennart 5.0** – `lennart5.json` beskriver källan (fastlåst version på Hugging Face), inställningarna och
  kontrollsumman som modelldatan måste ha. Arbetsflödet `.github/workflows/lennart5.yml` hämtar originalet,
  konverterar det med `tools/exportera_lfm2.py` (kopierad från AI-studio), kontrollerar kontrollsumman och lägger
  upp releasen.

GitHub tar högst 2 GiB per fil, så större paket delas i flera filer (`<namn>.del<k>av<n>.lennart`) som appen
sätter ihop vid importen.
