import 'dart:ui' show PlatformDispatcher;

/// Sprog: dansk, hvis telefonen er sat til dansk – ellers engelsk.
/// Teksterne skrives på dansk i koden; [tr] slår den engelske udgave op.
/// Pladsholdere skrives som {navn} og udfyldes fra [args].
bool get isDanish =>
    _forced ?? PlatformDispatcher.instance.locale.languageCode == 'da';

bool? _forced;

/// Kun til tests.
void forceLanguage({required bool danish}) => _forced = danish;

String tr(String da, [Map<String, Object?> args = const {}]) {
  var s = isDanish ? da : (_en[da] ?? da);
  args.forEach((k, v) => s = s.replaceAll('{$k}', '$v'));
  return s;
}

/// Navne på regioner, som serveren sender på dansk.
String trRegion(String name) {
  if (isDanish) return name;
  return _en[name] ?? name.replaceAll(' og ', ' & ');
}

/// "A og B" / "A, B og C".
String trJoin(List<String> names) {
  if (names.length <= 1) return names.join();
  final and = isDanish ? ' og ' : ' and ';
  return '${names.sublist(0, names.length - 1).join(', ')}$and${names.last}';
}

const _en = <String, String>{
  // regioner
  'Danmark': 'Denmark',
  'Storbyer': 'Big cities',
  'Europa': 'Europe',
  'Verden': 'World',
  'Hele verden': 'Whole world',
  'Storbritannien': 'Great Britain',
  'Vælg område': 'Pick an area',
  '{n} områder': '{n} areas',

  // fejl fra appen og serveren
  'Serveren svarede ikke ordentligt. Prøv igen.':
      'The server didn’t answer properly. Try again.',
  'Ugyldige indstillinger.': 'Invalid settings.',
  'Kunne ikke kontakte serveren. Tjek din forbindelse.':
      'Couldn’t reach the server. Check your connection.',
  'Der skete en fejl.': 'Something went wrong.',
  'Forbindelsen til spillet blev afbrudt.': 'Lost the connection to the game.',
  'Street View virker kun på iOS og Android.':
      'Street View only works on iOS and Android.',
  'Ukendt spilkode.': 'Unknown game code.',
  'Spillet er allerede i gang.': 'The game has already started.',
  'Spillet er fuldt.': 'The game is full.',
  'Kunne ikke hente områdets grænser. Prøv igen.':
      'Couldn’t load the area’s borders. Try again.',
  'Kunne ikke finde Street View-steder. Prøv igen.':
      'Couldn’t find Street View places. Try again.',
  'Ukendt område.': 'Unknown area.',
  'Kunne ikke oprette spillet.': 'Couldn’t create the game.',
  'Spillet findes ikke længere.': 'This game no longer exists.',
  'Du er ikke med i dette spil.': 'You’re not in this game.',
  'Ugyldigt gæt.': 'Invalid guess.',
  'Ukendt bruger.': 'Unknown user.',
  'Kun venner kan inviteres.': 'Only friends can be invited.',
  'Kunne ikke oprette bruger.': 'Couldn’t create user.',
  'En vennekode har 7 tegn.': 'A friend code has 7 characters.',
  'Det er din egen kode.': 'That’s your own code.',
  'Ingen med den vennekode.': 'Nobody has that friend code.',
  'Du har allerede mange venner!': 'You already have lots of friends!',
  'Vælg mellem 1 og 10 områder.': 'Pick between 1 and 10 areas.',

  // turspil
  'Du vandt! 🏆': 'You won! 🏆',
  '{name} vandt': '{name} won',
  'Din tur · runde {n} af {m}': 'Your turn · round {n} of {m}',
  'Venter på, at en ven kommer med': 'Waiting for a friend to join',
  'Venter …': 'Waiting …',
  'Venter på {names}': 'Waiting for {names}',

  // områdevælger
  'Kunne ikke hente kommuner og postnumre.':
      'Couldn’t load municipalities and postcodes.',
  'Du kan højst vælge {n} områder.': 'You can pick at most {n} areas.',
  'Ryd': 'Clear',
  'Færdig': 'Done',
  'Søg kommune, postnummer eller by': 'Search municipality, postcode or town',
  'Alle': 'All',
  'Kommuner': 'Municipalities',
  'Postnumre': 'Postcodes',
  'Prøv igen': 'Try again',
  'Vælg mindst ét område': 'Pick at least one area',
  'Brug {name}': 'Use {name}',
  'Brug {n} områder': 'Use {n} areas',

  // venner
  '{name} er nu din ven': '{name} is now your friend',
  'Fjern {name}?': 'Remove {name}?',
  'I forsvinder fra hinandens venneliste.':
      'You’ll disappear from each other’s friend lists.',
  'Behold': 'Keep',
  'Fjern': 'Remove',
  'Venner': 'Friends',
  'Din vennekode': 'Your friend code',
  'Giv den til en ven. Når den er tastet ind, er I venner begge veje.':
      'Give it to a friend. Once they’ve entered it, you’re friends both ways.',
  'Vennekoden er kopieret': 'Friend code copied',
  'Kopiér': 'Copy',
  'Tilføj en ven': 'Add a friend',
  'Vennens kode': 'Friend’s code',
  'Tilføj': 'Add',
  'Ingen venner endnu': 'No friends yet',
  'Dine venner': 'Your friends',
  'Når I er venner, kan du starte et spil på skift med dem direkte – uden at sende en kode.': 'Once you’re friends, you can start a turn-based game with them right away – no code needed.',
  'Fjern {name}': 'Remove {name}',

  // spil
  'Afbryd spillet?': 'Quit the game?',
  'Dine point i dette spil går tabt.': 'Your points in this game will be lost.',
  'Du kan ikke komme tilbage i samme spil.': 'You can’t rejoin the same game.',
  'Bliv': 'Stay',
  'Afbryd': 'Quit',
  'Forbinder …': 'Connecting …',
  'Plonk hopper rundt og finder steder …':
      'Plonk is hopping around finding places …',
  'Til forsiden': 'Back to start',
  'Find modspillere': 'Find opponents',
  'Venter på en modspiller …': 'Waiting for an opponent …',
  'Fandt {n} – starter om lidt …': 'Found {n} – starting soon …',
  'Region: {name}': 'Region: {name}',
  'Spilkode': 'Game code',
  'Koden er kopieret': 'Code copied',
  'Tryk for at kopiere og send den til dine venner.':
      'Tap to copy and send it to your friends.',
  '{n} runder · ingen tidsgrænse': '{n} rounds · no time limit',
  '{n} runder · {s} sek. pr. runde': '{n} rounds · {s} sec. per round',
  'Spillere ({n})': 'Players ({n})',
  '{name} (dig)': '{name} (you)',
  'Vært': 'Host',
  'Start spillet ({n} runder)': 'Start the game ({n} rounds)',
  'Venter på at værten starter …': 'Waiting for the host to start …',
  "Koden ser ikke rigtig ud. Tjek den og prøv igen.":
      "That code doesn't look right. Check it and try again.",
  "Koden passer ikke til nogen profil.": "That code doesn't match any profile.",
  "Din gendannelseskode": "Your recovery code",
  "Gem koden et sikkert sted, fx i Noter eller som et skærmbillede. Med den kan du få dine venner og spil tilbage på en ny telefon.": "Keep the code somewhere safe, like in Notes or as a screenshot. With it, you can get your friends and games back on a new phone.",
  "Del den ikke med andre – den virker som en adgangskode.":
      "Don't share it – it works like a password.",
  "Gendannelseskoden er kopieret": "Recovery code copied",
  "Gendan profil": "Restore profile",
  "Skriv eller indsæt din gendannelseskode. Profilen på denne telefon bliver erstattet.": "Type or paste your recovery code. The profile on this phone will be replaced.",
  "Gendannelseskode": "Recovery code",
  "Gendan": "Restore",
  "Velkommen tilbage, {name}!": "Welcome back, {name}!",
  "Ny telefon?": "New phone?",
  "Gem din gendannelseskode, så kan du få dine venner og spil på skift med over på en ny telefon.": "Save your recovery code so you can bring your friends and turn-based games to a new phone.",
  "Vis gendannelseskode": "Show recovery code",
  "Det er en vennekode – du finder dine venner under Venner.":
      "That's a friend code – you'll find your friends under Friends.",
  "Når du spiller med andre via en kode, bliver I automatisk venner. Næste gang kan du starte et spil på skift med dem direkte.": "When you play with others using a code, you automatically become friends. Next time you can start a turn-based game with them directly.",
  'Version {v}': 'Version {v}',
  'Skriv koden, du har fået af den, der startede spillet.':
      'Enter the code you got from whoever started the game.',
  "Spil Plonkadonk med mig! {about}Tryk på linket, eller brug koden {code} i appen: {url}": "Play Plonkadonk with me! {about}Tap the link, or use the code {code} in the app: {url}",
  "Invitationen er kopieret": "Invitation copied",
  "Send invitation": "Send invitation",
  "Send en invitation – eller giv din ven koden.":
      "Send an invitation – or give your friend the code.",
  "Eller tryk på koden for at kopiere den.": "Or tap the code to copy it.",
  "{region} · {n} runder": "{region} · {n} rounds",
  "Slettes i morgen, hvis ingen spiller": "Deleted tomorrow if nobody plays",
  "Slettes om {n} dage, hvis ingen spiller":
      "Deleted in {n} days if nobody plays",
  "Slet spillet?": "Delete the game?",
  "Giv op?": "Give up?",
  "Spillet slettes, og koden holder op med at virke.":
      "The game is deleted and the code stops working.",
  "Du forlader spillet, og de andre spiller videre uden dig.":
      "You leave the game, and the others carry on without you.",
  "Spil videre": "Keep playing",
  "Slet": "Delete",
  "Giv op": "Give up",
  "Gav op": "Gave up",
  "Slet spillet": "Delete game",
  "Spillet er slut og forsvinder fra din liste.":
      "The game is over and disappears from your list.",
  "Hvem?": "Who?",
  "Hvor?": "Where?",
  "Hvor længe?": "How long?",
  "Alene": "Solo",
  "Med venner": "With friends",
  "Tilfældige": "Random",
  "Spil i dit eget tempo.": "Play at your own pace.",
  "I spiller samtidig. Du får et link, du kan sende til dem.":
      "You play at the same time. You get a link to send them.",
  "Mod andre, der spiller lige nu. Altid 5 runder med 90 sekunder.":
      "Against others playing right now. Always 5 rounds of 90 seconds.",
  "Tilfældige modspillere findes kun i Danmark, Storbyer, Europa og Verden.": "Random opponents are only available in Denmark, Big cities, Europe and World.",
  "{n} runder": "{n} rounds",
  "Fri tid": "No limit",
  "Start": "Start",
  "Start og invitér": "Start and invite",
  "Nyt spil": "New game",
  "Dine spil": "Your games",
  "+{n} flere": "+{n} more",
  "Ingen spil i gang. Start et nyt – alene, med venner eller mod tilfældige.": "No games going. Start a new one – solo, with friends or against random players.",
  "Invitér en ny ven": "Invite a new friend",
  "Spil mod {name}": "Play against {name}",
  "Start spillet": "Start the game",
  "Når I har spillet sammen, står I på hinandens venneliste. Tryk på en ven for at starte et spil på skift.": "Once you have played together, you are on each other's friend list. Tap a friend to start a turn-based game.",
  "Tryk for at spille": "Tap to play",
  "Ingen venner endnu – send en invitation!":
      "No friends yet – send an invitation!",
  "Dig": "You",
  "Skift navn": "Change name",
  "Hvor som helst": "Anywhere",
  "Søg efter en by eller et sted i hele verden":
      "Search for a town or place anywhere in the world",
  "Inden for {km} km": "Within {km} km",
  "Søg efter en by eller et sted": "Search for a town or place",
  "Ingen steder fundet. Prøv et andet navn.":
      "No places found. Try another name.",
  "Hvor mange km fra {name}?": "How many km from {name}?",
  "Street View findes ikke alle steder. Bliver der for få billeder, så vælg et større område.": "Street View is not everywhere. If there are too few images, choose a larger area.",
  "Skriv fx Waterloo, Kyoto eller Skagen.": "Try Waterloo, Kyoto or Skagen.",
  "Spil her": "Play here",
  "Stedsøgningen virker ikke lige nu. Prøv igen.":
      "Place search is not working right now. Try again.",
  "Vælg et sted.": "Choose a place.",
  "Ukendt radius.": "Unknown radius.",
  "Plonk kan ikke få fat i serveren. Tjek internettet og prøv igen.":
      "Plonk can't reach the server. Check your internet and try again.",
  "Hvordan?": "How?",
  "I spiller på samme tid. Du får et link, du kan sende.":
      "You play at the same time. You get a link to send.",
  "Hver især, når det passer. I har op til 7 dage.":
      "Each of you when it suits you. You have up to 7 days.",
  "Vennelisten kunne ikke hentes. Du kan stadig starte og sende et link.":
      "Couldn't load your friends. You can still start and send a link.",
  "Du får et link, du kan sende. Når I har spillet sammen, står de her.": "You get a link to send. Once you've played together, they'll show up here.",
  "Vælg nogen, eller start og send et link.":
      "Pick someone, or start and send a link.",
  "Spillet kommer på deres liste. Du kan også sende et link til andre.":
      "The game appears on their list. You can also send a link to others.",
  "Start spil på skift": "Start turn-based game",
  "Med familie og venner – samtidig eller på skift.":
      "With family and friends – at the same time or taking turns.",
  "Mod andre, der spiller lige nu – 5 runder à 90 sekunder.":
      "Against others playing right now – 5 rounds of 90 seconds.",
  "Tilfældige spiller kun i de faste områder, så Danmark er valgt.":
      "Random games only use the fixed areas, so Denmark is selected.",
  "Tilfældige spiller kun i de faste områder.":
      "Random games only use the fixed areas.",
  "Hvor mange runder?": "How many rounds?",
  "Tryk for at ændre": "Tap to change",
  "Vælg et sted": "Choose a place",
  "Søg en by eller et sted i verden": "Search for a town or place in the world",
  "{km} km omkring": "{km} km around",
  "tryk for at ændre": "tap to change",
  "Invitér en ny": "Invite someone new",
  "Når I har spillet sammen, kommer I på hinandens venneliste.":
      "Once you've played together, you're on each other's friend list.",
  "Tryk på en ven for at fjerne dem.": "Tap a friend to remove them.",
  "Redigér": "Edit",
  "Ingen spil i gang. Tryk Nyt spil for at spille alene, med familie og venner eller mod tilfældige.": "No games going. Tap New game to play solo, with family and friends or against random players.",
  "Vis alle spil ({n})": "Show all games ({n})",
  "Version {v} er klar.": "Version {v} is ready.",
  "{names} er her nu – spil med!": "{names} is here now – join in!",
  "{names} gætter nu …": "{names} is guessing now …",
  "Med {names}": "With {names}",
  "Chat": "Chat",
  "Åbn chatten": "Open the chat",
  "1 ny besked": "1 new message",
  "{n} nye beskeder": "{n} new messages",
  "Svar": "Reply",
  "Anmeld besked": "Report message",
  "Beskeden sendes til Plonkadonk.": "The message is sent to Plonkadonk.",
  "Bloker {name}": "Block {name}",
  "Du ser ikke flere beskeder fra {name}.":
      "You won't see more messages from {name}.",
  "Tak. Beskeden er anmeldt.": "Thanks. The message has been reported.",
  "{name} er blokeret.": "{name} is blocked.",
  "Fortryd": "Undo",
  "Skriv til de andre i spillet. Kun dem, der er med, kan se chatten. Hold en god tone – tryk længe på en besked for at anmelde den eller blokere afsenderen.": "Write to the others in the game. Only players in the game can see the chat. Keep it friendly – press and hold a message to report it or block the sender.",
  "Kun dem i spillet kan se chatten. Tryk længe på en besked for at anmelde den eller blokere afsenderen.": "Only players in the game can see the chat. Press and hold a message to report it or block the sender.",
  "Skriv en besked": "Write a message",
  "Send": "Send",
  "Dig, {time}: {text}": "You, {time}: {text}",
  "{name}, {time}: {text}": "{name}, {time}: {text}",
  "Anmeld eller bloker": "Report or block",
  "Godt gået!": "Well done!",
  "Haha!": "Haha!",
  "Wow!": "Wow!",
  "Heldig!": "Lucky!",
  "Tæt på!": "So close!",
  "Av!": "Ouch!",
  "Send en reaktion": "Send a reaction",
  "Reaktioner": "Reactions",
  "{name}: {emoji} {text}": "{name}: {emoji} {text}",
  "Spil": "Play",
  "spil nu eller når det passer dig.": "play now or whenever suits you.",
  "Runde {n} af {m}. {names} er her nu – I spiller den sammen.":
      "Round {n} of {m}. {names} is here now – you're playing it together.",
  "Du ser resultatet af runde {n}, så snart {names} har gættet.":
      "You'll see the result of round {n} as soon as {names} has guessed.",
  "Er her – gætter runde {n} nu": "Here – guessing round {n} now",
  "Hent": "Get it",
  "Skjul": "Hide",
  "Erstat profilen?": "Replace the profile?",
  "Venner og spil på skift fra profilen på denne telefon forsvinder herfra. Gem først denne telefons gendannelseskode, hvis du vil kunne få dem tilbage.": "Friends and turn-based games from this phone's profile will disappear from here. Save this phone's recovery code first if you want them back.",
  "Erstat": "Replace",
  "Skriv dit navn først.": "Enter your name first.",
  "Et kvarter": "A neighbourhood",
  "En bydel eller lille by": "A district or small town",
  "En by": "A town",
  "Byen og egnen omkring": "The town and the area around it",
  "En landsdel": "A region",
  "Et helt land eller mere": "A whole country or more",
  "Her er for få billeder": "Too few images here",
  "Plonk fandt næsten ingen Street View-billeder her. Prøv et andet sted.":
      "Plonk found almost no Street View images here. Try another place.",
  "Plonk fandt kun få Street View-billeder inden for {km} km. Prøv et større område.": "Plonk found only a few Street View images within {km} km. Try a larger area.",
  "Tilbage": "Back",
  "Prøv {km} km": "Try {km} km",
  "Hvor stort et område?": "How big an area?",
  "{size} – {km} km fra {name}. Jo mindre område, jo sværere.":
      "{size} – {km} km from {name}. The smaller the area, the harder.",
  "Leder efter billeder …": "Looking for images …",
  "Vælg stedet": "Choose this place",
  "Rul ned": "Scroll down",
  "Mere": "More",
  "Jeg er inviteret": "I've been invited",
  "Du ser et billede fra et sted i verden og gætter, hvor det er. Tryk Nyt spil for at spille alene eller med familien.": "You see a picture from somewhere in the world and guess where it is. Tap New game to play solo or with family.",
  "Ny – send link": "New – send link",
  "Spillet dukker op på deres liste i appen.":
      "The game shows up on their list in the app.",
  "Du får et link, du kan sende til nye.":
      "You get a link to send to new players.",
  "Du får et link, du kan sende til dem. Når I har spillet sammen, står de her.": "You get a link to send them. Once you've played together, they'll show up here.",
  "Du spiller nu, de andre når de har tid – inden for 7 dage.":
      "You play now, the others when they have time – within 7 days.",
  "I spiller nu, på samme tid – fx når I sidder sammen eller ringer. Du sender et link.": "You play now, at the same time – e.g. when you're together or on the phone. You send a link.",
  "Andre spillere": "Other players",
  "Med familie og venner. Er I her samtidig, spiller I sammen – ellers tager de deres tur, når de har tid.": "With family and friends. If you're here at the same time, you play together – otherwise they take their turn when they have time.",
  "Mod nogen, du ikke kender, der spiller lige nu – 5 runder à 90 sekunder.": "Against people you don't know who are playing right now – 5 rounds of 90 seconds.",
  "Mod andre spillere kan man kun bruge de faste områder, så Danmark er valgt.": "Against other players only the fixed areas can be used, so Denmark is selected.",
  "Mod andre spillere kan man kun bruge de faste områder.":
      "Against other players only the fixed areas can be used.",
  "Uden ur": "No clock",
  "Skift": "Change",
  "{who} udfordrer dig i Plonkadonk: Hvor godt kender du {region}?":
      "{who} challenges you in Plonkadonk: How well do you know {region}?",
  "{who} udfordrer dig i Plonkadonk!": "{who} challenges you in Plonkadonk!",
  "Jeg": "I",
  "spil, når det passer dig.": "play whenever it suits you.",
  "vi spiller samtidig.": "we'll play at the same time.",
  "Tryk her: {url}": "Tap here: {url}",
  "(Har du appen, kan du også bruge koden {code}.)":
      "(If you have the app, you can also use the code {code}.)",
  "Din profil": "Your profile",
  "Vis kode til ny telefon": "Show code for a new phone",
  "Har du en kode fra en anden telefon?":
      "Do you have a code from another phone?",
  "Hent profil fra anden telefon": "Bring profile from another phone",
  "Her er for få vejbilleder": "Too few street images here",
  "Plonk har traltet rundt omkring {name} og fandt næsten ingen vejbilleder. Prøv et andet sted.": "Plonk trudged around {name} and found almost no street images. Try another place.",
  "Plonk har traltet rundt omkring {name} og fandt kun få vejbilleder inden for {km} km. Prøv et større område.": "Plonk trudged around {name} and found only a few street images within {km} km. Try a larger area.",
  "Andet sted": "Another place",
  "Plonk kigger efter vejbilleder …": "Plonk is looking for street images …",
  "Plonk kunne ikke tjekke billederne – vi prøver alligevel.":
      "Plonk couldn't check the images – we'll try anyway.",
  "Plonk fandt masser af vejbilleder her.":
      "Plonk found plenty of street images here.",
  "For få vejbilleder her.": "Too few street images here.",
  "Pointene tilpasses området, så det er fair.":
      "Points are adjusted to the area, so it is fair.",
  "{size} – billederne findes inden for {km} km fra {name}. Jo mindre område, jo sværere.": "{size} – the images are within {km} km of {name}. The smaller the area, the harder.",
  "Senest": "Recent",
  "Skriv en by eller et sted – eller prøv et af disse:":
      "Type a town or place – or try one of these:",
  "Vælg et andet sted": "Choose another place",
  "{km} km omkring {name}": "{km} km around {name}",
  "Mod andre spillere": "Against other players",
  "På skift med {names}": "Taking turns with {names}",
  "5 runder à 90 s": "5 rounds of 90 s",
  "uden ur": "no clock",
  "{n} s pr. runde": "{n} s per round",
  "Vælg én eller flere. Uden valg får du et link, du kan sende.":
      "Pick one or more. Without a choice you get a link to send.",
  "Spillet dukker op på jeres liste i appen.":
      "The game shows up on your lists in the app.",
  "Du får også et link til nye – I spiller alle i samme spil.":
      "You also get a link for new players – you're all in the same game.",
  "Plonk valgte {km} km – her er nok vejbilleder.":
      "Plonk chose {km} km – there are enough street images here.",
  "Her er for få vejbilleder inden for {km} km.":
      "Too few street images within {km} km.",
  "Plonk kunne ikke tjekke vejbillederne.":
      "Plonk couldn't check the street images.",
  "Spillet er allerede slut.": "The game is already over.",
  "Der er ingen andre lige nu": "Nobody else is here right now",
  "Plonk har kigget sig om i {name}, men ingen andre leder efter et spil. Du kan spille alene, eller blive og vente lidt endnu.": "Plonk looked around {name}, but nobody else is looking for a game. You can play solo, or stay and wait a bit longer.",
  "Spil alene i stedet": "Play solo instead",
  "Bliv ved med at vente": "Keep waiting",
  "Venter der allerede nogen, spiller I i det område, de valgte.":
      "If someone is already waiting, you play in the area they chose.",
  "Flyt til ny telefon": "Move to a new phone",
  "Åbn Plonkadonk på den nye telefon, og vælg Din profil → Hent profil fra anden telefon. Scan så denne kode.": "Open Plonkadonk on the new phone and choose Your profile → Bring profile from another phone. Then scan this code.",
  "QR-kode til at flytte din profil": "QR code for moving your profile",
  "Eller skriv koden:": "Or type the code:",
  "Gem den gerne som skærmbillede – men vis den ikke til andre. Den virker som en adgangskode.": "Feel free to save it as a screenshot – but do not show it to others. It works like a password.",
  "Scan QR-kode": "Scan QR code",
  "Scan QR-koden på den anden telefon – eller skriv koden. Profilen på denne telefon bliver erstattet.": "Scan the QR code on the other phone – or type the code. The profile on this phone will be replaced.",
  "Plonk kan ikke bruge kameraet. Giv Plonkadonk adgang til kameraet i telefonens indstillinger – eller skriv koden i stedet.": "Plonk can't use the camera. Give Plonkadonk camera access in the phone's settings – or type the code instead.",
  "Det er ikke en Plonkadonk-kode. Find QR-koden under Din profil på den anden telefon.": "That's not a Plonkadonk code. Find the QR code under Your profile on the other phone.",
  "Hold kameraet over QR-koden på den anden telefon.":
      "Hold the camera over the QR code on the other phone.",
  "I har ikke spillet mod hinanden endnu": "You haven't played each other yet",
  "Dig mod {name}: {w}–{l}": "You vs {name}: {w}–{l}",
  "({n} uafgjort)": "({n} drawn)",
  "Scoretavle med venner": "Leaderboard with friends",
  "Point i gennemsnit pr. runde med venner":
      "Average points per round with friends",
  "Spil med venner – så kommer I på tavlen.":
      "Play with friends and you'll show up here.",
  "{name} ligger sidst – udfordr {name}!": "{name} is last – challenge {name}!",
  "{games} spil – {wins} – {points} point i alt":
      "{games} games – {wins} – {points} points in total",
  "1 sejr": "1 win",
  "{n} sejre": "{n} wins",
  "1 spil – kommer med efter {n}": "1 game – joins the board after {n}",
  "{games} spil – kommer med efter {n}":
      "{games} games – joins the board after {n}",
  "Udfordr {name}": "Challenge {name}",
  "Gem profil med e-mail": "Save profile with email",
  "Log ind med e-mail": "Sign in with email",
  "Så kan du altid få dine point, venner og spil tilbage – også hvis du mister telefonen.": "Then you can always get your points, friends and games back – even if you lose your phone.",
  "Har du spillet før, får du din profil tilbage. Ellers laver vi en ny.": "If you've played before, you get your profile back. Otherwise we make a new one.",
  "Din e-mail": "Your email",
  "Tjek din mail": "Check your email",
  "Plonk har sendt en mail til {email}. Tryk på knappen i mailen på denne telefon – eller skriv koden her:": "Plonk has sent an email to {email}. Tap the button in the email on this phone – or type the code here:",
  "Kode fra mailen": "Code from the email",
  "Kan du ikke finde mailen? Kig i spam. Den er fra Plonk fra Plonkadonk.":
      "Can't find the email? Check spam. It's from Plonk fra Plonkadonk.",
  "Log ind": "Sign in",
  "Send mail": "Send email",
  "Ret e-mail eller send igen": "Change email or send again",
  "Skift til {name}s profil?": "Switch to {name}'s profile?",
  "{email} hører til en anden profil end den, der er på telefonen nu. Venner og spil på skift fra profilen her forsvinder fra telefonen.": "{email} belongs to a different profile than the one on this phone. Friends and turn-based games from the profile here will disappear from the phone.",
  "Du er logget ind som {name}.": "You are signed in as {name}.",
  "Gem din profil": "Save your profile",
  "Gem profilen med din e-mail. Så kan du altid få point, venner og spil tilbage – også hvis du mister telefonen.": "Save the profile with your email. Then you can always get points, friends and games back – even if you lose your phone.",
  "Gem med e-mail": "Save with email",
  "Gemt med {email}": "Saved with {email}",
  "Har du gemt profilen med e-mail på en anden telefon, så log ind her. Du kan også bruge QR-koden.": "If you saved your profile with email on another phone, sign in here. You can also use the QR code.",
  "På den nye telefon: log ind med {email}. Du kan også bruge QR-koden.":
      "On the new phone: sign in with {email}. You can also use the QR code.",
  "Har du spillet før? Log ind med e-mail": "Played before? Sign in with email",
  'Afbryd spillet': 'Quit the game',
  'Runde {n}/{m}': 'Round {n}/{m}',
  '{n}/{m} har gættet': '{n}/{m} have guessed',
  'Forbinder igen …': 'Reconnecting …',
  'Gæt sendt – venter på de andre …': 'Guess sent – waiting for the others …',
  'Gæt sendt …': 'Guess sent …',
  'Gæt på kortet': 'Guess on the map',
  'Hvor er du?': 'Where are you?',
  'Tryk på kortet for at sætte en nål': 'Tap the map to drop a pin',
  'Bekræft gæt': 'Confirm guess',
  'Tiden løb ud …': 'Time ran out …',
  'PLONK! Lige i plet!': 'PLONK! Spot on!',
  'Wow, tæt på!': 'Wow, so close!',
  'Ikke dårligt!': 'Not bad!',
  'Varmt … men ikke helt': 'Warm … but not quite',
  'Hov, det var langt væk': 'Oops, that was far off',
  'Øv! Helt ude i skoven': 'Ouch! Way off in the woods',
  'Her var det': 'It was here',
  'Runde {n} af {m}': 'Round {n} of {m}',
  'Intet gæt': 'No guess',
  'Nåede ikke at gætte': 'Didn’t guess in time',
  '{n} point i alt': '{n} points in total',
  '{n} i alt': '{n} total',
  'Slutstilling om {n} s': 'Final standings in {n} s',
  'Næste runde om {n} s': 'Next round in {n} s',
  '{n} m væk': '{n} m away',
  '{n} km væk': '{n} km away',
  '{n} m fra stedet': '{n} m from the spot',
  '{n} km fra stedet': '{n} km from the spot',
  'Slutstilling': 'Final standings',

  // forsiden
  'Plonk finder steder …': 'Plonk is finding places …',
  'Hvordan vil I spille?': 'How do you want to play?',
  'På skift': 'Take turns',
  'Du gætter først, så er det din vens tur på samme sted. I spiller, når det passer jer.': 'You guess first, then it’s your friend’s turn at the same spot. Play whenever it suits you.',
  'Samtidig': 'At the same time',
  'I spiller lige nu, alle på én gang – med ur på. Når alle har gættet, ser I, hvem der kom tættest.': 'You all play right now, at the same time – against the clock. When everyone has guessed, you see who got closest.',
  'Hvad hedder du?': 'What’s your name?',
  'Dit navn': 'Your name',
  'Annullér': 'Cancel',
  'Gem': 'Save',
  'Bloker {name}?': 'Block {name}?',
  'Du ser ikke flere beskeder fra {name} i nogen spil og får ingen notifikationer om dem. Du kan fjerne blokeringen igen under Din profil.': 'You won’t see messages from {name} in any game, and you won’t get notifications about them. You can unblock them again under Your profile.',
  'Bloker': 'Block',
  'Blokeret i chatten': 'Blocked in the chat',
  'Du ser ikke beskeder fra dem og får ingen notifikationer om deres beskeder.':
      'You don’t see their messages and get no notifications about them.',
  'Fjern blokering': 'Unblock',
  'Spiller lige nu': 'Playing right now',
  'Spillede for {n} min. siden': 'Played {n} min. ago',
  'Spillede for 1 time siden': 'Played 1 hour ago',
  'Spillede for {n} timer siden': 'Played {n} hours ago',
  'Spillede i går': 'Played yesterday',
  'Spillede for {n} dage siden': 'Played {n} days ago',
  'Spillede for en uge siden': 'Played a week ago',
  'Spillede for {n} uger siden': 'Played {n} weeks ago',
  'Har ikke spillet i lang tid': 'Hasn’t played in a long time',
  'Tilfældige modspillere findes kun i Danmark, Storbyer, Europa og Verden. Opret et spil med venner for at spille i dine egne områder.': 'Random opponents are only available in Denmark, Big cities, Europe and World. Create a game with friends to play in your own areas.',
  'Deltag med kode': 'Join with a code',
  'Deltag': 'Join',
  'Hvor i verden står du?': 'Where in the world are you?',
  'Dine spil på skift': 'Your turn-based games',
  'Hvor vil du hen?': 'Where do you want to go?',
  'Egne områder': 'Your own areas',
  'Vælg kommuner eller postnumre': 'Pick Danish municipalities or postcodes',
  'Tryk igen for at ændre': 'Tap again to change',
  'Runder': 'Rounds',
  'Tid pr. runde': 'Time per round',
  'Fri': 'None',
  'Spil alene': 'Play solo',
  'Spil med venner': 'Play with friends',
  'Har en kode': 'Have a code',
  'Find tilfældige modspillere': 'Find random opponents',
  'Tilfældige spil kører altid 5 runder med 90 sekunder.':
      'Random games always have 5 rounds of 90 seconds.',
  'Skriv dit navn': 'Enter your name',
  'Hej, {name}': 'Hi, {name}',
  'Lavet med ❤️ i Dyssegård': 'Made with ❤️ in Dyssegård',
  'Spil {code}': 'Game {code}',
  'Mod {names} · {region}': 'Vs {names} · {region}',
  'Kunne ikke hente status': 'Couldn’t load status',
  'Hvem skal med?': 'Who’s playing?',
  'Vælg mindst én ven': 'Pick at least one friend',
  'Start spil med {name}': 'Start game with {name}',
  'Start spil med {n} venner': 'Start game with {n} friends',
  'Start med en kode i stedet': 'Use a code instead',

  // spil på skift
  'Gættet blev ikke gemt: {e}': 'The guess wasn’t saved: {e}',
  'Koden {code} er kopieret': 'Code {code} copied',
  'Fjern spillet?': 'Remove the game?',
  'Spillet forsvinder fra din liste. De andre kan stadig se det.':
      'The game disappears from your list. The others can still see it.',
  'Spil på skift': 'Turn-based game',
  'Fjern fra listen': 'Remove from list',
  'Stilling': 'Standings',
  'Du vandt!': 'You won!',
  'Alle {n} runder er spillet.': 'All {n} rounds have been played.',
  'Din tur!': 'Your turn!',
  'Spil runde 1 nu. Din ven spiller samme sted bagefter.':
      'Play round 1 now. Your friend plays the same spot afterwards.',
  'Runde {n} af {m}.': 'Round {n} of {m}.',
  'Venter på en ven': 'Waiting for a friend',
  'Send koden. Når din ven har spillet runde 1, er det din tur igen.': 'Send the code. Once your friend has played round 1, it’s your turn again.',
  'Nu er det {names}s tur': 'It’s {names}’s turn',
  'Nu er det de andres tur': 'It’s the others’ turn',
  'Når {names} har gættet runde {n}, er det din tur igen. Siden opdaterer af sig selv.': 'When {names} has guessed round {n}, it’s your turn again. This page updates by itself.',
  'Gemmer …': 'Saving …',
  'Spil runde {n}': 'Play round {n}',
  'Giv din ven koden. Den skal skrives under "Har en kode".':
      'Give your friend the code. They enter it under "Have a code".',
  'Kopiér koden': 'Copy code',
  'Har gættet runde {n}': 'Has guessed round {n}',
  'Mangler runde {n}': 'Hasn’t played round {n}',
  'Venter på de andres gæt': 'Waiting for the others’ guesses',
  'Du fik {n} point': 'You got {n} points',
  'Tilbage – du kan spille runden senere':
      'Back – you can play the round later',
  '{n} point': '{n} points',
  'Nu er det {names}s tur på samme sted. Du ser gættet, når det er sendt.': 'Now it’s {names}’s turn at the same spot. You’ll see their guess once it’s in.',
  'Videre': 'Continue',
  'Venter på de andre ({n}/{m})': 'Waiting for the others ({n}/{m})',
  'Se slutstillingen': 'See final standings',
  'Næste runde': 'Next round',
  'Tilbage til start': 'Back to start',
  'Glædelig jul!': 'Merry Christmas!',
  'Til:': 'To:',
  'Fra:': 'From:',
  'Hej! Hvad er dit fornavn?': 'Hi! What’s your first name?',
  'Hvad er dit fornavn?': 'What’s your first name?',
  'Fornavn': 'First name',
  'Senere': 'Later',
  'Glædelig jul, {name}!': 'Merry Christmas, {name}!',
  'Overraskelse, {name}!': 'Surprise, {name}!',
  'Overraskelse!': 'Surprise!',
  'Du fandt Plonks hemmelige gave': 'You found Plonk’s secret present',
  'Tryk for at lukke': 'Tap to close',
  'Går videre af sig selv om {n} s': 'Continues by itself in {n} s',
  'Plonk, Plonkadonks maskot': 'Plonk, Plonkadonk’s mascot',
  'Chatten kræver en profil.': 'The chat needs a profile.',
  'Chatten kræver, at alle i spillet har en profil.':
      'The chat needs everyone in the game to have a profile.',
  'Kun venner kan chatte.': 'Only friends can chat.',
  'Vælg en ven.': 'Choose a friend.',
  'Du er ikke med i denne chat.': 'You are not in this chat.',
  'Der er ingen venner at udfordre.': 'There are no friends to challenge.',
  'Skriv til din ven. Chatten følger med fra spil til spil, og kun I kan se den. Hold en god tone – tryk længe på en besked for at anmelde den eller blokere afsenderen.':
      'Write to your friend. The chat carries on from game to game, and only you can see it. Keep it friendly – press and hold a message to report it or block the sender.',
  'Kun I kan se chatten. Tryk længe på en besked for at anmelde den eller blokere afsenderen.':
      'Only you can see the chat. Press and hold a message to report it or block the sender.',
  'Chat med {name}': 'Chat with {name}',
  'Chat med {name} – nye beskeder': 'Chat with {name} – new messages',
  'Uafgjort!': 'It’s a draw!',
  'Udfordr {names} igen': 'Challenge {names} again',
  'Plonk vælger et tilfældigt sted.': 'Plonk picks a random place.',
  'Eller samme sted igen: {place}': 'Or the same place again: {place}',
  'Se runderne': 'See the rounds',
};
