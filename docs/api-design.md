# V — Design standard 0.2 (V6)

Review V5 · Terminologia, interfacce e leggi di composizione · 8 dicembre 2026

**Status: baseline progettuale V6; firme candidate da compilare, non garanzie di implementazione.** Questo documento integra l'atlante V6; in caso di conflitto, le decisioni qui proposte prevalgono sugli sketch storici dopo approvazione del proprietario. Non cambia automaticamente i contratti DRIFT. Baseline da provare: V 0.5.3, commit `c53fad065b549fcb50406f59aeea1b1c320541af`; DRIFT schema 0.3, revisione `2d527eae15e500cf60a4269af2bfd74d0adc1a34`. Le firme candidate richiedono compile-probe su tale baseline. Le API native sono riscontrate nella documentazione corrente, non compilate su quel commit.

## 01 · Review: decisioni prima del codice

Il catalogo è sufficientemente ampio. Congelare le 223 superfici e le 925 voci dichiarate; modificare la semantica e i confini, non inseguire altri conteggi. Un'unica grammatica non significa una singola interfaccia per tutto.

| Riscontro diretto | Conseguenza | Decisione proposta |
|---|---|---|
| Registro: 223 nodi, 449 archi, DAG | Valido come inventario logico | Mantenere come tracciabilità storica |
| 36 famiglie, 183 archi, una SCC di 30 nodi | Famiglie non equivalgono a pacchetti | Non derivare automaticamente import dal catalogo |
| 11 coorti incluso differito, 55 archi, una SCC di 11 nodi | La roadmap dei pacchetti non è un DAG | Separare import reali e relazioni di progetto |
| 179 owner distinti, 390 archi, 3 SCC non banali (26, 3, 2 nodi) | Accorpare per owner non basta | Owner di concetto distinto da unità di build |
| `net.protocols` ha owner `net` non presente come superficie; `contracts` ha owner esterno `DRIFT` | Owner non sempre indirizzabile con ID di scheda | Registro owner con categoria native/external/module; non aggiungere una libreria fittizia |
| Chiusura transitiva P0 include collections, cpu, random | Prerequisiti P1 non si possono ignorare | Ordine di implementazione da grafo runtime/dev verificato |
| Coda: `try_pop()` con sum type nella scheda ma `try_push(...)!` negli esempi generali | Convenzioni incompatibili | Separare coda locale e coda concorrente; un solo contratto per ciascuna |
| Storage: `cursor.next()?` nell'inventario | Un errore I/O rischia di sembrare fine dei dati | Cursor fallibile esplicito; iteratori puri nativi |
| Context: `ctx := context.with_timeout(...)` negli sketch | Si omette la funzione di cancellazione | Usare la firma di vlib e rilasciare la risorsa |
| Clock: parsing RFC3339 con offset preservato | Semantica non garantita da ogni rappresentazione `time.Time` | Verificare roundtrip; conservare offset originale solo se il dominio lo richiede |
| `Capability`, `Approval`, `Receipt` compaiono anche nelle schede AI | Possibili doppioni con security e DRIFT | Ownership distinto per autorizzazione runtime e approvazione del comportamento |
| Test stateful del contatore: su 1.024 operazioni, 47 accettate e 977 rifiutate; raggiunge il limite ai passi 16, 1, 64, 5 (indice zero) | Molte operazioni su stato saturo, copertura limitata di transizioni valide | Generatori state-aware, reset/ricreazione, test espliciti sui confini |
| Modello del contatore usa lo stesso predicato di accettazione del SUT | Rischio di errore condiviso | Oracle aritmetico allargato a i64 e confronti indipendenti |
| Contratto del contatore confronta stringa di errore esatta | Test fragile rispetto alla formulazione | Codice semantico stabile, testo solo se parte del comportamento pubblico |
| `ci/run-drift.sh` crea evidenze fresche e conserva il log ma invoca `gate` senza fase esplicita | Pilot non equivale a rilascio qualificato | Distinguere gate locale e release gate esplicito, verificare requisiti per fase |
| Runner PR presuppone toolchain/bridge/viste già installati; workflow protetto non attivo nel template | CI non ancora end-to-end | Un pilot positivo, negativo e missing evidence con protezione reale |
| 14 profili generano fixture didattiche, non implementazioni di dominio | Nessuna qualificazione per il semplice fatto di scegliere un profilo | Verifiche sulla libreria reale obbligatorie prima della stabilità |
| Mutation probe non classifica i nonzero | Corretto non dichiarare mutation score | Separare errori build/timeout da mutante ucciso |

SCC = componente fortemente connessa. Le SCC degli owner misurano la contrazione del grafo logico, non gli import. Il conteggio delle operazioni del test è ottenuto riproducendo in Python il generatore e il predicato presenti nello ZIP, non eseguendo V.

## 02 · Filosofia: dieci regole

1. Native first: `[]T`, `map`, `string`, `?T`, `!T`, `IError`, `time`, `io`, `context` prima di inventare tipi.
2. Una parola, un significato nel proprio dominio. Non serve imporre lo stesso tipo a domini diversi.
3. Un proprietario per ogni concetto; più implementazioni solo se sostituibili o semanticamente diverse.
4. API concreta prima dell'interfaccia. Interfaccia solo con due implementazioni/consumatori reali o un confine esterno documentato.
5. Default sicuri. Controllo avanzato opzionale; niente builder o runtime globale per una funzione pura.
6. Costi visibili: copia, allocazione, lock, I/O, attesa, perdita, precisione e durata di validità.
7. Invarianti locali prima delle astrazioni globali. Non promettere garanzie di ownership statiche non offerte da V.
8. Piccoli protocolli componibili al posto di gerarchie di classi o interfacce enormi.
9. Verifica del comportamento con DRIFT; test indipendenti, native testing e strumenti di misura come produttori di evidenze.
10. Nessun tipo condiviso se aumenta import, codice o difficoltà d'uso senza un vantaggio misurabile.

**Test di semplicità:** una funzione pura deve potersi usare in una riga; una risorsa deve rendere chiaro come aprirla, utilizzarla e chiuderla. Il percorso normale non deve richiedere conoscenza di provider, dispatcher, contratti o architettura interna.

## 03 · Dizionario dei nomi pubblici

Nomi inglesi, `snake_case` per funzioni/campi, `PascalCase` per tipi. Preferire nomi concreti a `Manager`, `Engine`, `Helper`, `Factory`, `Service`, `Base`, `Impl`, salvo significato tecnico preciso. Vietare prefissi V artificiali e nomi decorativi. Non ripetere il namespace: `ring.new`, non `ring.new_ring_buffer`; in un modulo con molte strutture `collections.new_ring` è invece descrittivo. Nomi logici del catalogo non sono import VPM verificati. Pubblicare sotto namespace organizzativo reale, usare alias dove necessario e rispettare vlib.

| Nome | Significato normativo | Non significa |
|---|---|---|
| `new` / `new_x` | Costruire valore/oggetto locale | Aprire rete o avviare worker nascosti |
| `init` | Inizializzazione esplicita di stato già esistente, se necessaria | Secondo costruttore obbligatorio |
| `open` | Acquisire una risorsa esterna | Allocare semplice array |
| `connect` | Stabilire una connessione | Registrare una configurazione |
| `start` / `stop` | Iniziare/terminare attività | Creare/distruggere automaticamente la risorsa |
| `close` | Terminare accesso/risorsa secondo lifecycle | Garantire flush o commit impliciti |
| `acquire` / `release` | Ottenere/restituire quota o lease | Trasferimento di ownership generico |
| `reset` | Tornare a stato iniziale riutilizzabile | Liberare ogni risorsa o cancellare storage persistente |
| `clear` | Rimuovere contenuto; capacità trattenuta o rilasciata da contratto | Distruggere l'oggetto |
| `get` | Lettura per chiave/ID; nessun I/O esterno in API locali | Fetch di rete occulto |
| `at` | Accesso indicizzato | Ricerca o chiave arbitraria |
| `find` | Ricerca, risultato opzionale se assenza ordinaria | Inserimento automatico |
| `contains` / `has_x` | Predicato | Modifica dello stato |
| `is_x` | Stato o proprietà booleana | Validazione con diagnostica |
| `len` | Numero di elementi | Byte occupati o capacità |
| `cap` | Capacità in elementi senza crescita prevista | Limite di memoria totale |
| `size_bytes` | Dimensione espressa in byte, ambito documentato | RSS o costo complessivo implicito |
| `reserve` | Preparare capacità, può allocare | Aumentare len |
| `resize` | Cambiare len e inizializzare/rimuovere elementi secondo contratto | Riservare soltanto |
| `insert` | Aggiungere una nuova entry; conflitto rifiutato per chiavi uniche | Upsert implicito |
| `set` | Assegnare/upsert dove previsto; su indice richiede esistenza | Mutare tutte le occorrenze |
| `replace` | Sostituire entry esistente | Crearla se mancante |
| `remove` | Rimuovere; esito dell'assenza documentato | Liberare risorsa condivisa altrui |
| `push` / `pop` | Inserire/estrarre da estremità definita | Attesa non dichiarata |
| `peek` | Osservare prossimo elemento senza consumarlo | Copia profonda automatica |
| `try_x` | Tentativo non bloccante; nessuna attesa di disponibilità | Qualsiasi operazione che restituisce errore |
| `read` / `write` | I/O parziale ammesso, quantità restituita | Trasferimento completo garantito |
| `read_all` / `write_all` | Completare il trasferimento o riportare errore | Atomicità in presenza di I/O parziale |
| `fetch` | Recupero da origine esterna | Getter locale |
| `next` | Avanzare una posizione nella sequenza | Accesso ripetibile senza avanzamento |
| `scan` | Aprire iterazione su insieme o snapshot | Materializzare tutti i risultati |
| `view` | Vista potenzialmente alias, non ownership | Copia o snapshot |
| `clone` | Nuovo valore indipendente per la profondità promessa | Sempre copia profonda di ogni risorsa |
| `copy_into` | Copiare in destinazione fornita | Creare una destinazione implicita |
| `take` | Estrarre e invalidare/rimuovere la fonte secondo contratto | Borrow o copia ordinaria |
| `sort` / `sorted` | Mutare / produrre sequenza ordinata indipendente | Alternare mutazione silenziosamente |
| `map` / `map_into` | Trasformare allocando output / scrivere in output fornito | Pipeline lazy implicita |
| `encode` / `decode` | Traduzione da/verso rappresentazione | Validazione di tutte le policy di dominio |
| `parse` / `format` | Testo → valore / valore → testo | Serializzazione binaria implicita |
| `validate` | Controllare e restituire diagnostica/errore, senza mutare | Correggere input in silenzio |
| `normalize` | Trasformare in forma canonica documentata | Rendere automaticamente valido |
| `plan` | Preparare strategia e risorse riutilizzabili | Eseguire effetti previsti |
| `run` | Eseguire lavoro/piano con effetti espliciti | Implicitamente autorizzare |
| `flush` | Trasferire dati pendenti al livello dichiarato | Durabilità su disco garantita |
| `sync` | Sincronizzare con un confine esplicito (replica o storage) | Termine universale privo di contesto |
| `commit` | Confermare transazione, con atomicità/durabilità dichiarate | Flush generico |
| `rollback` | Annullare transazione non confermata | Invertire effetti già esterni |
| `snapshot` | Stato stabile ad un punto/versione dichiarata | Vista live |
| `restore` / `replay` | Ripristinare snapshot / riprodurre eventi registrati | Ripetere I/O e azioni esterne senza controllo |
| `merge` | Combinare versioni con legge specifica | Convergenza automatica o assenza di conflitti |
| `measure` / `estimate` | Osservazione misurata / inferenza o stima | Precisione o certezza implicita |
| `authorize` | Valutare o produrre autorità esplicita | Eseguire l'effetto |
| `verify` | Controllare un'evidenza rispetto a regola, risultato esplicito | Prova universale di correttezza |

**Suffissi**: `_into` indica destinazione fornita; `_in_place` solo quando una coppia di nomi altrimenti sarebbe ambigua; `_unchecked` solo interno o confine unsafe motivato; `_approx` dichiara semantica approssimata; `_bytes`, `_ns`, `_ms` quando il tipo non esprime unità. Non usare `_fast` come promessa di prestazioni o precisione diversa. `Options` per scelte dell'operazione, `Config` per configurazione duratura, `Stats` per contatori descrittivi, `Report` per risultati diagnostici. Unità e clock domain fanno parte della semantica, non sono semplici commenti.

## 04 · Risultati, errori, assenza e stati normali

Nessun `Result[T]` o `Optional[T]` proprietario. Una funzione `T` non promette recupero da OOM/panic di runtime; `?T` rappresenta assenza ordinaria, `!T` errore gestibile. Un solo wrapper Option/Result è ammesso nella firma documentata di V; non inventare sintassi `!?T` o concatenazioni di propagazione. Quando l'operazione può terminare normalmente senza valore **e** fallire, occorre un esito esplicito. Nei casi semplici usare tuple; per stati ricchi un tipo locale. Non generalizzare `Outcome`.

| Caso | Firma candidata | Interpretazione |
|---|---|---|
| Funzione totale su dominio dichiarato | `len() int` | Nessun errore applicativo |
| Lookup locale | `get(key K) ?T` | Assenza normale |
| Operazione fallibile | `open(path string) !File` | Errore propagabile |
| Operazione senza payload | `close() !` | Successo o errore |
| Tentativo semplice | `try_push(value T) !bool` | true accettato, false pieno, errore per closed o guasto |
| Tentativo con payload | `try_pop() !(T, bool)` | bool false se vuoto; valore ignorato, errore se chiusa e drenata |
| Cursor fallibile | `next() !(T, bool)` | bool false = fine normale; errore = non fine |
| Stato multi-esito | sum type locale | Solo quando gli esiti normali sono più di due o il payload non può avere valore dummy |

Le tuple con `bool` sono sketch da compile-probe; `T` ignorato quando false deve essere rappresentabile senza violare invarianti/costi. In caso contrario usare un tipo somma discriminato locale (da verificare sul compilatore), non un dummy invalido. Non intercettare tutti gli errori con `or { break }` salvo fine sequenza verificata. Per API remote `get` locale vs `fetch` esterno: un'interfaccia di database può usare `get` come termine di dominio se dichiara esplicitamente I/O, non fingere che sia un getter in-memory.

Errori: usare `IError` e tipi/codici stabili di dominio solo quando il chiamante deve discriminare. Non analizzare `err.msg()` per il flusso di controllo. Testare messaggi esatti soltanto quando il testo è parte del contratto. Definire almeno: invalid input, not found (se errore e non assenza), closed, canceled, timeout, conflict, unavailable, limit exceeded, unsupported, corrupt. Non introdurre necessariamente un enum globale: lo stesso codice numerico in due moduli non è automaticamente la stessa causa. Dichiarare cosa succede allo stato dopo errore: unchanged, partial progress con quantità, oppure esito incerto da riconciliare. Retry solo se sicuro o idempotente.

## 05 · Interfacce minime: native first

Le interfacce appartengono al **consumatore** quando descrivono una dipendenza locale. Appartengono a vlib o a un modulo condiviso solo quando la semantica è realmente comune. Usare implementazioni concrete e funzioni quando non serve dispatch dinamico. Le firme seguenti sono specifiche candidate, non un file V unico compilabile; i nomi delle librerie proposte sono logici.

| Famiglia | Interfaccia / forma | Proprietario | Decisione |
|---|---|---|---|
| Valore / errore | `?T`, `!T`, `IError` | V | Nativo |
| Iterazione infallibile | `next() ?T` | V / tipo concreto | Nativo, supporta `for` |
| I/O byte | `io.Reader`, `io.Writer` | vlib | Riutilizzare |
| Context | `context.Context` | vlib | Riutilizzare |
| Clock | `now() time.Time`; elapsed monotono separato | consumatore / time | Interfaccia locale se simulato |
| Random | funzione o piccolo provider esplicito | consumatore / rand | Non confondere RNG deterministico con crypto |
| Cursor fallibile | `next() !(T, bool)` | storage/query/codec | Convenzione; tipo locale |
| Sink tipizzato | `write(batch) !int` o `send(ctx, item) !` | flow | Distinguere quantità da messaggio atomico |
| Buffer/view | `[]T`, `view`, `clone`, `*_into` | V / memory | Contratto prima del wrapper |
| Workspace | tipo concreto con operazioni specifiche | algoritmo | Pattern, non interfaccia universale |
| Handle | tipo di ID associato a store | collections.slots / dominio | Identità e generazione verificabili |
| Resource / lease | `close() !`, `release()` ove appropriato | risorsa concreta | Lifecycle, non base class |
| State transition | `step(state, event) !Transition` | dominio | Funzione pura, output tipizzato |
| Provider | interfaccia specifica al dominio | consumatore | Capacità e cost model espliciti |
| Scenario / oracle | fixture + funzione/driver concreto | test | Solo dev, DRIFT per contratti/evidenze |

### Iterator: zero nuova infrastruttura

```v
struct CounterIter {
    limit int
mut:
    index int
}

fn (mut it CounterIter) next() ?int {
    if it.index >= it.limit {
        return none
    }
    value := it.index
    it.index++
    return value
}
```

Forma nativa documentata: `for value in iter` può consumare un tipo con `next() ?T`. Lo snippet illustra la forma, non è compilato. Per un cursor fallibile (proposta):

```v
for {
    row, ok := cursor.next()!
    if !ok {
        break
    }
    consume(row)
}
```

Non imporre `Cursor[T]` a tutte le collezioni. La chiusura del cursor dipende dal possesso di snapshot/risorsa; dichiarare se le righe sono possedute o invalidate al prossimo `next`.

### I/O: firme native di riferimento

```v
// Estratto delle firme pubbliche documentate di vlib, non ridefinire.
interface Reader {
mut:
    read(mut buf []u8) !int
}
interface Writer {
mut:
    write(buf []u8) !int
}
```

`io.Reader` documenta EOF con `io.Eof`, non semplicemente 0; riutilizzare il comportamento della versione fissata. Non convertirlo indiscriminatamente in errore di dominio o successo. Read/write possono essere parziali; il wrapper all-or-error non garantisce rollback dei byte già trasferiti. Per byte, usare io; per messaggi con backpressure, specificare un contratto di flow.

### Context: propagare, non iniettare tutto

```v
import context
import time

fn example() {
    mut parent := context.background()
    mut ctx, cancel := context.with_timeout(mut parent, 2 * time.second)
    defer { cancel() }
    // Passare ctx solo a operazioni che ne hanno bisogno.
}
```

Sketch basato sulla convenzione vlib; compilare sulla baseline prima di adottare. Context primo parametro dopo receiver, non contenitore di servizi/allocator/permessi. Le operazioni pure non ricevono context. Deadline, cancellazione e completamento concorrente devono avere esiti definiti. Niente promessa di interruzione immediata di una chiamata esterna non cancellabile.

### Code: distinguere la struttura dal runtime

| Operazione | Ring locale bounded | Queue concorrente bounded |
|---|---|---|
| Creazione | `ring.new[T](capacity)!` | `queue.new[T](capacity)!` |
| Inserimento | `push(value) !` (full = errore) | `try_push(value) !bool` (false = full) |
| Estrazione | `pop() ?T` (empty = none) | `try_pop() !(T, bool)` (false = empty) |
| Attesa | Non prevista | `push(ctx, value) !`, `pop(ctx) !T` |
| Chiusura | Nessun close per valore locale se non serve | `close() !` o `close()` secondo failure model; drenaggio FIFO |

Contratto scelto per queue: chiusa rifiuta inserimento; elementi già presenti rimangono estraibili; chiusa e drenata è errore terminale distinto da empty temporaneo, timeout e cancel. Si può scegliere un esito terminale normale tipizzato in un'API di stream, ma non cambiare arbitrariamente questa semantica. `try` non aspetta disponibilità, non significa lock-free o wait-free. Definire zero capacity (rifiutare nel ring, non confondere con rendezvous channel), contesa e fairness. Ring locale: zero value non utilizzabile per push, salvo implementazione che lo rende esplicitamente valido.

### Workspace e kernel: due livelli soltanto

```v
// API candidata: uso comune.
value := kernels.dot(a, b)!
// Output fornito, senza allocazione dichiarata soltanto se verificata.
kernels.add_into(a, b, mut out)!
// Solo per chi riusa risorse e dimensioni.
mut plan := fft.new_plan(input.len)!
plan.run_into(input, mut output)!
```

`_into` non garantisce automaticamente zero allocazioni; dichiarare scratch, alias, input/output shape, allineamento e gestione degli errori. `Plan` non deve essere generico universale. Il default numerico deve essere dichiarato: overflow, NaN/Inf, precisione, ordine delle riduzioni e riproducibilità. La variante approssimata è esplicita. Non forzare un allocator o context sulle operazioni scalari.

## 06 · Registro semantico: cosa condividere davvero

Tre livelli: **nativo** = nessun nuovo tipo; **pattern** = stessa convenzione ma tipi locali; **candidato condiviso** = estrarre solo dopo due usi reali, prove e confini stabili. Gli owner sotto sono responsabilità semantiche, non import obbligatori.

| Concetto | Owner | Livello | Confine |
|---|---|---|---|
| Value, Option, Result, Error | V | Nativo | Nessun wrapper concorrente |
| Time/Duration | time | Nativo | Wall clock non misura elapsed |
| Cancellation/Deadline | context | Nativo + pattern | Tempo monotono dove necessario, non tempo causale |
| Reader/Writer | io | Nativo | Byte I/O, non stream generico |
| Range discreto | types o locale | Pattern | [start,end), checked arithmetic; distinto da intervallo scientifico |
| Interval | science.interval | Candidato | Inclusività, rounding, enclosure e precisione |
| Id/Key | dominio | Pattern | Tipo opaco se possibile; scope esplicito |
| Handle | collections.slots | Candidato | Index, generation e identità store; rifiuta stale e cross-store |
| Buffer/View | memory + V | Pattern | Mutabilità, alias, lifetime; slice nativa prima di wrapper |
| Layout | memory | Candidato | Byte stride, alignment, checked offsets |
| Shape | tensor | Candidato | Rank, dimensioni, stride, dtype; non layout ABI universale |
| Workspace | operatore | Pattern | Scratch per chiamata/piano; non lasciare riferimenti invalidi |
| Resource/Lease | resources o risorsa | Pattern | Owner del rilascio, stato duplicato coordinato; niente RAII presunto |
| Budget | resources | Pattern | Quota consumata/prenotata, enforcement verificato |
| Schema | schema | Candidato | Versione/formato; schema wire distinto da layout memoria |
| Batch | columnar o flow | Pattern | Colonne/schema per dati, gruppo di eventi per flow; non stesso tipo |
| Cursor | consumatore | Pattern | Pure vs fallible, ownership e fine distinti |
| Revision | dominio | Pattern | Contatore locale, versione MVCC, causalità non intercambiabili |
| Change/History | state / journal | Pattern | Delta/versione; snapshot distinto da vista |
| Transaction | storage | Locale | Durabilità e isolamento; nessuna transazione universale per AI/network |
| Event/Effect | dominio | Pattern | Event è un fatto; Effect richiesta di lavoro; non confondere comando |
| Receipt | dominio esecutore | Pattern | Risultato osservato, correlazione e esito incerto; non autorizzazione |
| Capability/Permit/Approval | security | Candidato | Capability è autorità; permit è decisione circoscritta; approval è consenso, non firma DRIFT |
| Provenance | security.provenance | Pattern | Origine, trust, identificatori; non prova di correttezza |
| Observation/Estimate | observations | Candidato | Fonte, clock domain, unità e incertezza; assenza ≠ zero |
| Frame/Pose/Transform | robotics.frames / geometry | Locale | Frame fisico contestuale; algebra geometrica riusabile |
| Plan/Provider | dominio | Pattern | Capacità, costi e precisione; non supertipo computazionale |
| Scenario/Model/Oracle | check | Pattern dev | Generatore + stato + aspettativa indipendente |
| Evidence/Assurance | DRIFT | Esterno dev | Schema upstream, non nuovo gate |

**Prima estrazione consigliata:** nessuna mega-libreria `core`. Partire da leggi di naming, time/context nativi, test di leggi e ring locale. Workspace/Observation/Handle diventano condivisi solo se i verticali ne dimostrano l'utilità. In particolare non unificare tutti i `Frame`, `Model`, `Buffer`, `Event`, `Context`, `Resource`, `Session`, `Token`, `Receipt` e `Revision` solo perché omonimi.

## 07 · Contratto di un tipo o di un'operazione

Ogni API pubblica deve dichiarare **solo gli aspetti applicabili**. Docstring vicino al codice; dettagli di dominio nei test e nei contratti DRIFT. Nessun file TOML parallelo al comportamento approvato.

| Aspetto | Domanda |
|---|---|
| Input e precondizioni | Quali valori, unità, shape, limiti e valori zero sono ammessi? |
| Successo | Cosa cambia? Quale proprietà è garantita? |
| Assenza / errore | Quali esiti normali, quali errori? Quale stato rimane? |
| Ownership | Chi possiede il risultato, chi rilascia, quando si invalida? |
| Concorrenza | Single owner, externally synchronized, thread-safe? Cosa è atomico? |
| Costi | Complessità, allocazioni, copy/borrow, lock, blocking, I/O? |
| Numerica | Overflow, precisione, tolleranza e riproducibilità? |
| Tempo / risorse | Timeout, deadline, saturazione, recovery? |
| Compatibilità | Target, ABI, formato e versione? |
| Evidenza | Quali test/DRIFT cases misurano davvero il comportamento? |

Esempio docstring candidato:

```v
// pop removes the oldest element, or returns none when empty.
// Time O(1); no allocation after construction (for the stated T).
// Not thread-safe. Does not close or release resources stored in T.
fn (mut r Ring[T]) pop() ?T
```

Firma isolata a fini di specifica, non dichiarazione completa da compilare. Il contratto di errore atomico non va promesso se la funzione può aver fatto I/O parziale. Nessuna garanzia non testata di zero-copy, zero allocation, lock-free o hard real-time. Per risorse copiabili: non affermare che V impedisca double free; scegliere owner unico per convenzione verificata oppure stato di rilascio condiviso/handle con validazione, documentare copie e invalidazione, testare close ripetuto e fallimenti parziali. Per RAII non affidarsi al solo nome `Lease`.

## 08 · Architettura e packaging senza cicli

Direzione degli import desiderata: applicazione → dominio → primitive → vlib/piattaforma. Testing e DRIFT sono un piano dev separato. Gli adapter implementano interfacce del consumatore o traducono al confine; il core non deve importare tutti i provider. Se c'è una dipendenza reciproca inevitabile nel prototipo, tenere insieme il codice e ridurre il confine prima di estrarre repository. Non creare uno strato `common` per nascondere cicli.

| Tipo di relazione | Significato | Entra nel DAG runtime? |
|---|---|---|
| `runtime_import` | Import reale nel codice di produzione | Sì |
| `test_import` | Test, fixture, oracle e benchmark | No, grafo dev separato |
| `tool` | CLI, generatori, verifier | No |
| `provider` | Backend/adapter opzionale | Sì solo nel profilo che lo importa |
| `concept` | Riuso di semantica o riferimento progettuale | No |
| `external` | ABI, servizio, tool esterno | Separato, con licenza/versione/trust |

Il registro V5 non classifica ciascun arco: non riclassificare automaticamente 449 relazioni sulla base dei nomi. Annotare e verificare gli import reali. Un modulo può avere un contratto locale che segue la stessa grammatica senza importare il tipo di un altro modulo. Le dipendenze devono essere minime e dichiarate; test del DAG runtime dopo build di ogni profilo. Le dieci coorti rimangono ipotesi, non release plan definitivo.

### Tre slice iniziali, non tre framework

| Slice | Implementare | Riutilizzare | Non introdurre ancora |
|---|---|---|---|
| Ring locale | Fixed capacity, FIFO, error atomicity, iterator se utile | `[]T`, `?T`, `!`, assert | Scheduler, allocator globale, queue lock-free |
| Pipeline telemetry offline simulata | Observation minima, clock simulabile, batch, spool adapter | time/context/io, ring se compatibile | Tutti i protocolli, HAL universale |
| AI locale verificabile | Adapter modello, output tipizzato, eval e policy indipendente | context, codec/schema nativi o maturi | Runtime agentico universale, GPU scheduler proprietario |

Estrarre una struttura solo quando due slice o due componenti reali ne condividono leggi e costi. Prima mettere a confronto 2 API concrete. Aggiungere un'astrazione deve ridurre la somma del codice e del coupling, non spostarlo.

## 09 · Leggi matematiche e suite di conformità

Una legge è una proprietà verificabile su un dominio specificato. Non costruire una gerarchia `Monoid`/`Functor` obbligatoria. Usare funzioni e generics semplici, con law tests applicabili ai tipi concreti.

| Legge | Esempio | Limite da esplicitare |
|---|---|---|
| Identità | combine(x, empty) = x | empty deve essere neutro nel dominio |
| Associatività | combine(combine(a,b),c) = combine(a,combine(b,c)) | Float generalmente non esatto |
| Commutatività | merge(a,b) = merge(b,a) | Non tutti i merge o reducer |
| Idempotenza | merge(a,a) = a | Non equivale a dedup di effetti esterni |
| Round-trip | decode(encode(x)) = x | Equivalenza semantica e versione |
| Inverso | inverse(transform)(transform(x)) ≈ x | Tolleranza, invertibilità, frame |
| Monotonicità | revision nuova non precede vecchia | Ordine parziale/locale distinto |
| Conservazione | somma iniziale = somma finale + flussi | Unità e confine del sistema |
| Error atomicity | failed add leaves state unchanged | Solo per operazioni che lo promettono |
| Refinement | optimized(input) ≈ reference(input) | Oracle indipendente, tolleranza |
| Boundedness | 0 ≤ len ≤ capacity | Dopo ogni operazione, errori inclusi |
| Ownership | stale handle non risolve dopo release | Wraparound e cross-store |

L'API di test deve essere altrettanto semplice dell'API di produzione: `test_...` + `assert`, helper locali per generare e minimizzare; una suite condivisa solo per una legge effettivamente comune. Per FFI test di ABI e ownership; per provider conformance, eseguire la stessa suite contro reale e fake; per SIMD confronto con scalare su tails, allineamenti, page boundary, feature e NaN. Concorrenza: stress reale, race detector se supportato, controllo di linearizzabilità quando promessa; simulazione non sostituisce esecuzione reale.

## 10 · Review testing e standard delle evidenze

Il template V5 è utile come kickoff, non come attestazione. Il test stateful V5 saturava presto e usava un oracle simile al codice. Il template V6 introduce ricreazione periodica, generazione state-aware, oracle i64 e contatori di transizioni; esecuzione V ancora da verificare. Migliorare prima la qualità dei test, poi la quantità. Per il ring scegliere un modello semplice `[]T` con capacità esplicita e operazioni generate; verificare sequenza, len, stato dopo errore e wrap-around. Includere sequenze valide/invalidanti, input minimo/massimo, reset, vuoto/pieno e shrinking che preserva il fallimento. Salvare seed, sequenza, target, toolchain e commit. Non usare il medesimo codice interno per calcolare l'atteso.

| Livello | Obbligo minimo prima di dichiarare stabile |
|---|---|
| Base | Format, compilazione, esempi pubblici eseguiti, unit e casi limite |
| Leggi | Property e model/differential quando applicabile; generatori e controesempi riproducibili |
| Confini | Input malformati, failure injection, lifetime/overflow, cancellazione e saturazione |
| Compatibilità | API diff e golden vectors se formato pubblico, piattaforme realmente supportate |
| Prestazioni | Benchmark ripetibili con qualità equivalente, baseline, incertezza, regressioni dichiarate |
| Sicurezza | Threat model, isolamento, provider revisionato, test negativi; supply chain |
| Dominio | AI eval, storage recovery, IoT offline, scientific convergence, HIL solo se pertinente |
| Release | DRIFT cases approvati e osservazioni reali, verifier fidato, acceptance indipendente dove richiesta |

Per errori numerici distinguere accuratezza assoluta, relativa, ULP, errore statistico e non finiti; non imporre `epsilon` globale. Le leggi stocastiche richiedono distribuzioni, seed, intervalli di confidenza, soglie e potenza adeguata; non trasformare singolo output in prova. Test di AI richiedono dataset separati, versione del modello, valutazione qualitativa e policy; nessuna equivalenza generica per parafrasi. Per IoT/robotica: dati registrati, clock domain/freshness, simulazione e HIL su piattaforma pertinente; nessuna certificazione safety-critical implicita.

### DRIFT: una sola fonte autorevole

- I contratti approvati vivono in `.drift/contracts/`. Profili/config/approval e trust root protetti. Nessuna autoapprovazione da parte di agenti.
- `check`, `bench`, `simulation` e adapter formali producono osservazioni/misure/receipts compatibili con schema upstream; non inventano un gate concorrente. Nessun DRIFT nel runtime di produzione.
- Test bridge deve invocare realmente SUT, non leggere l'atteso e riproporlo. Conservare evidence fresca e metadati di discovery, ma non confondere evidenza prodotta da codice PR con acceptance fidata.
- Pilot obbligatorio: caso verificato, comportamento errato, test mancante, contratto cambiato senza approvazione, osservazione insufficiente; verificare anche protected workflow e trust root. La CI fidata non esegue codice PR con segreti.
- `verified` = aspettative dimostrate secondo protocollo, non prova universale. `killed` = sensibilità al mutante contrattuale, non mutation score dell'implementazione. Le funzionalità dipendono da edizione e bridge: verificare esplicitamente.
- Per release, usare la fase esplicita documentata (es. `drift gate .drift/contracts --events "$DRIFT_EVENTS" --phase release`), con policy, profili e receipts effettivamente richiesti. Il comando è una proposta d'integrazione, non un gate già configurato o eseguito.

## 11 · Template per review di una nuova API

Copiare questa checklist nel PR template o `docs/api-design.md`. Non costituisce un secondo contratto: il comportamento approvato resta in DRIFT.

- [ ] L'operazione è descritta da una parola già definita o da un termine di dominio motivato.
- [ ] L'API usa tipi V/vlib quando sufficienti; il nuovo tipo ha un solo owner semantico.
- [ ] L'esempio base è corto, compila e non richiede un framework.
- [ ] Assenza, errore e stati normali sono distinti; nessun errore operativo viene nascosto.
- [ ] Mutazione, copia, ownership, lifetime e costo sono dichiarati.
- [ ] `try` non attende disponibilità; `into` non alloca output implicito; la garanzia di no allocation è provata se dichiarata.
- [ ] Semantica temporale/numerica, concorrenza e risorse documentate ove applicabili.
- [ ] L'interfaccia ha almeno due implementazioni reali o un confine specifico; nessun supertipo universale.
- [ ] Gli import effettivi non introducono cicli o dipendenze di testing in produzione.
- [ ] Test negativi, proprietà e reference oracle coprono i comportamenti promessi.
- [ ] La modifica del comportamento approvato passa per review DRIFT indipendente.
- [ ] Le garanzie non provate sono marcate candidate/experimental; i benchmark non sostituiscono correttezza.

### Politica di evoluzione

Aggiungere un verbo al dizionario solo se manca un significato necessario. Preferire un termine di dominio riconosciuto a un sinonimo artificiale. Registrare decisioni incompatibili tramite ADR e review del contratto; nessuna rinomina massiva del catalogo finché non esistono API reali. Definire stable solo dopo compile-probe e conformance. Tutto ciò che richiede ownership lineare, effect tracking o generic dispatch non validato resta esperimento di linguaggio, non garanzia pubblica.

## 12 · Riferimenti e limiti dell'audit

Artefatti analizzati localmente: `V_Ecosistema_Industriale_v5.html`, `V_Ecosistema_Industriale_v5_registry.json`, `V_Repo_Template_v5.zip` (86 entry). Audit statico dei grafi e dei file di test/CI; simulazione del generatore del contatore in Python. V e DRIFT assenti. Non è stato eseguito un gate DRIFT, compilato uno snippet V o verificato un import reale. Nessuna modifica ai tre artefatti originali. Le raccomandazioni sono decisioni candidate, non esiti certificati.

Fonti di riferimento (consultate per le forme native e/o già documentate nella V5):

- [V — Custom iterators](https://docs.vlang.io/statements-%26-expressions.html): next opzionale e `for`.
- [V — Type declarations, Option/Result, IError](https://docs.vlang.io/type-declarations.html).
- [V — io](https://modules.vlang.io/io.html): Reader, Writer, Eof e partial I/O.
- [V — context](https://modules.vlang.io/context.html): cancellazione, deadline, propagazione e primo parametro.
- [V — references](https://docs.vlang.io/references.html) e [V — types](https://docs.vlang.io/v-types.html): non dedurre lifetime statici da una firma.
- [V — default compiler](https://docs.vlang.io/the-default-compiler.html): verificare generic/interface dispatch sulla toolchain fissata.
- [Rust API Guidelines](https://rust-lang.github.io/api-guidelines/), [Go Code Review Comments](https://go.dev/wiki/CodeReviewComments): convenzioni di API, non trasferimento automatico delle garanzie.
- [DRIFT — Guarantees, revisione fissata](https://github.com/rad-ox/drift/blob/2d527eae15e500cf60a4269af2bfd74d0adc1a34/GUARANTEES.md), [bridge V](https://github.com/rad-ox/drift/blob/2d527eae15e500cf60a4269af2bfd74d0adc1a34/docs/bridges.md), [governance](https://github.com/rad-ox/drift/blob/2d527eae15e500cf60a4269af2bfd74d0adc1a34/docs/ci-governance.md).

**Prossimo passo:** un ring bounded completo, con API approvata, oracle indipendente e DRIFT operativo. Poi riutilizzare soltanto ciò che si dimostra utile in una seconda applicazione. Non serve un'altra versione dell'atlante prima di questo esperimento.

## 13 · Applicazione nella V6

- Catalogo V4/V5 conservato: le firme degli sketch storici non sono API approvate. In caso di conflitto, seguire il presente standard; in un repository reale prevale il comportamento DRIFT approvato.
- Le 449 relazioni originali restano `concept` (tracciabilità progettuale, non import); nessuna dipendenza runtime inferita automaticamente. Il registro degli import sarà popolato da codice effettivo.
- Il contatore demo usa `value()` per il valore scalare, `error_with_code` e `err.code()`; il campo DRIFT `error` del profilo `library-api@1` conserva il codice decimale come stringa, non il testo diagnostico. Successo = stringa vuota. Nessuna approvazione inclusa.
- Il pilot locale e la fase release di DRIFT sono separati. La fase release non sostituisce la governance protetta e l’acceptance indipendente.
- Il checker Python degli import è un controllo statico limitato delle dichiarazioni locali: non sostituisce compilatore, risoluzione VPM o analisi delle configurazioni.
- Prima milestone: ring locale bounded, senza scheduler o context. Specifica candidata in `docs/ring-pilot.md`; implementazione e qualificazione da completare con V e DRIFT reali.
