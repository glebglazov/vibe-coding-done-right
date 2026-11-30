# ADR-0031: An AI Provider's model list comes live from the provider

Settles the model selection that ADR-0001 left for later. Each Cloud AI Backend's screen gains a Model row once its key is set. It opens a searchable list that the app fetches from the backend's own models endpoint every time the list opens, with no copy kept on disk. The person picks one model per backend. The pick is stored on this device only, under `ai_processing_<backend>_model`, and every AI call to that backend asks for it. A backend with no pick asks for its `defaultModel`, the model it asked for before this change. Search text that names no listed model can be used as a model ID as typed, so a model the list leaves out, or a list that failed to load, never blocks a pick.

## Considered Options

- **A Model Catalog in Shared, as the glossary first described it.** Rejected: a list written into the source goes stale with each model release, and OpenRouter alone offers hundreds of models.
- **The live list with catalog entries marked Recommended on top.** Rejected: it keeps the stale list and adds code to merge the two.
- **Sync the pick between the Mac and the phone.** Rejected for now: it needs an iCloud key-value store entitlement on both apps.
- **A model per Mode on the Mac.** Rejected for now: a new Mode field makes an older Mac build drop every custom Mode.

## Consequences

The list needs the network and a working key. Without them the picker shows the backend's error and the current model, and still takes a typed ID. OpenAI's list has no field that marks chat models, so `CloudModelLister` keeps chat models by name.
