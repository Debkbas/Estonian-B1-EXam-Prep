/// Rada's own writing tasks in the official form (harno.ee): a message of
/// about 50 words with three points to cover, and a letter of about 100.
library;

enum WritingKind {
  message(50),
  letter(100);

  /// About how many words it takes.
  final int words;
  const WritingKind(this.words);

  bool fits(int count) => count >= words * .8 && count <= words * 1.3;
}

class WritingTask {
  final String et, en;

  /// Estonian and English.
  final List<(String, String)> phrases;

  /// One way to do it, for comparing afterwards.
  final String sample;
  const WritingTask(this.et, this.en,
      {required this.phrases, required this.sample});
}

List<WritingTask> writingTasks(WritingKind kind) =>
    kind == WritingKind.message ? messageTasks : letterTasks;

/// New ones go at the end: an unfinished mock remembers its place here.
const messageTasks = <WritingTask>[
  WritingTask(
    'Sa jääd homme tööle hiljaks. Kirjuta ülemusele sõnum: miks sa hiljaks jääd, millal sa tuled ja mida sa enne teed.',
    'You will be late for work tomorrow. Write to your boss: why, when you will arrive and what you do first.',
    phrases: [
      ('Kahjuks jään ma homme hiljaks.', 'Unfortunately I will be late tomorrow.'),
      ('Ma jõuan tööle umbes kell …', 'I will get to work at about …'),
      ('Enne pean ma …', 'Before that I have to …'),
      ('Vabandan ebamugavuse pärast.', 'I apologise for the inconvenience.'),
    ],
    sample:
        'Tere, Marko! Kahjuks jään ma homme tööle hiljaks. Mu poeg on haige ja ma pean temaga hommikul arsti juurde minema. Arsti aeg on kell üheksa. Ma jõuan tööle umbes kell üksteist. Enne saadan sulle kodust aruande, sest see on juba valmis. Vabandan ebamugavuse pärast. Kui midagi on kiire, siis palun helista mulle. Tervitades Anna',
  ),
  WritingTask(
    'Sul on pühapäeval sünnipäev. Kirjuta naabrile sõnum: millal pidu algab, kui kaua see kestab ja miks võib natuke lärmi olla.',
    'Your birthday is on Sunday. Write to your neighbour: when the party starts, how long it lasts and why it may be a little loud.',
    phrases: [
      ('Mul on pühapäeval sünnipäev.', 'It is my birthday on Sunday.'),
      ('Pidu algab kell …', 'The party starts at …'),
      ('See kestab umbes kella …-ni.', 'It lasts until about …'),
      ('Kui me segame, siis palun anna märku.', 'If we disturb you, please let us know.'),
    ],
    sample:
        'Tere, hea naaber! Mul on pühapäeval sünnipäev ja ma kutsusin sõbrad külla. Pidu algab kell neli ja kestab umbes kella üheksani. Meid on kümme inimest ja me kuulame ka muusikat, sellepärast võib natuke lärmi olla. Kui me sind segame, siis palun helista mulle. Tule ka ise meie juurde kooki sööma! Tervitades Olga korterist 12',
  ),
  WritingTask(
    'Sa leidsid trepikojast võtmed. Kirjuta naabritele teade: millised võtmed need on, kust sa need leidsid ja kuidas sinuga ühendust võtta.',
    'You found keys in the stairwell. Write a notice to your neighbours: what the keys look like, where you found them and how to reach you.',
    phrases: [
      ('Leidsin eile trepikojast …', 'Yesterday I found … in the stairwell.'),
      ('Need olid … kõrval.', 'They were next to …'),
      ('Kui need on sinu omad, siis …', 'If they are yours, then …'),
      ('Olen kodus pärast kella …', 'I am at home after …'),
    ],
    sample:
        'Head naabrid! Leidsin eile õhtul meie trepikojast võtmed. Need olid esimesel korrusel postkastide kõrval põrandal. Võtmeid on kolm: kaks suurt ja üks väike. Nende küljes on punane pall. Kui need on sinu võtmed, siis palun helista mulle või tule korterisse number 8. Ma olen kodus iga päev pärast kella kuut. Minu telefoninumber on 5555 1234. Tervitades Pavel',
  ),
  WritingTask(
    'Sa ei saa täna arsti juurde minna. Kirjuta perearstikeskusele: miks sa ei saa tulla, millal sa sooviksid uut aega ja mis on sinu telefoninumber.',
    'You cannot go to the doctor today. Write to the surgery: why, when you would like a new appointment and your phone number.',
    phrases: [
      ('Mul on täna kell … arsti aeg.', 'I have an appointment today at …'),
      ('Kahjuks ei saa ma tulla, sest …', 'Unfortunately I cannot come because …'),
      ('Sooviksin uut aega.', 'I would like a new appointment.'),
      ('Mulle sobib …', '… suits me.'),
    ],
    sample:
        'Tere! Mul on täna kell kaks doktor Tamme juures aeg. Kahjuks ei saa ma tulla, sest mu auto läks katki ja ma olen praegu Tartus. Sooviksin uut aega. Mulle sobib järgmisel nädalal esmaspäev või kolmapäev, kõige parem pärast kella kolme. Minu telefoninumber on 5555 1234. Palun vabandust ja aitäh abi eest! Lugupidamisega Irina Petrova',
  ),
  WritingTask(
    'Sa müüd oma vana jalgratast. Kirjuta kuulutus: milline ratas on, kui palju see maksab ja kuidas sinuga ühendust võtta.',
    'You are selling your old bicycle. Write an advertisement: what it is like, the price and how to reach you.',
    phrases: [
      ('Müüa …', 'For sale: …'),
      ('Ratas on heas korras.', 'The bicycle is in good condition.'),
      ('Hind on … eurot.', 'The price is … euros.'),
      ('Kui oled huvitatud, siis helista.', 'If you are interested, call me.'),
    ],
    sample:
        'Müüa naiste jalgratas! Ratas on sinist värvi ja viis aastat vana, aga heas korras. Sellel on suur korv ja uued tuled. Ma sõitsin rattaga ainult suvel. Nüüd ostsin uue ratta ja vana pole enam vaja. Hind on 80 eurot. Ratast saab vaadata Tartu kesklinnas. Kui oled huvitatud, siis helista õhtul numbril 5555 1234. Tervitades Maria',
  ),
  WritingTask(
    'Sa lähed nädalaks reisile. Kirjuta naabrile sõnum: kui kaua sa ära oled, mida on vaja teha ja kus on võti.',
    'You are going away for a week. Write to your neighbour: how long you are away, what needs to be done and where the key is.',
    phrases: [
      ('Ma sõidan nädalaks ära.', 'I am going away for a week.'),
      ('Kas sa saaksid …?', 'Could you …?'),
      ('Võti on …', 'The key is …'),
      ('Toon sulle midagi head.', 'I will bring you something nice.'),
    ],
    sample:
        'Tere, Kati! Ma sõidan homme puhkusele ja olen ära terve nädala. Tulen tagasi järgmisel pühapäeval. Kas sa saaksid minu lilli kasta? Piisab, kui teed seda kaks korda nädalas. Palun võta ka kirjad postkastist välja. Võti on minu õe käes, tema elab korteris number 5. Suur aitäh! Toon sulle Itaaliast midagi head. Tervitades Elena',
  ),
  WritingTask(
    'Sul on uus telefoninumber. Kirjuta kolleegidele sõnum: miks number muutus, mis on uus number ja millal sulle helistada võib.',
    'You have a new phone number. Write to your colleagues: why it changed, what the new number is and when they may call you.',
    phrases: [
      ('Mul on uus telefoninumber.', 'I have a new phone number.'),
      ('Kaotasin oma telefoni ära.', 'I lost my phone.'),
      ('Palun ärge vanale numbrile helistage.', 'Please do not call the old number.'),
      ('Mulle võib helistada …', 'You can call me …'),
    ],
    sample:
        'Tere, kolleegid! Mul on alates tänasest uus telefoninumber. Kaotasin eile bussis oma telefoni ära ja vana number enam ei tööta. Uus number on 5555 1234. Palun kirjutage see endale üles ja ärge enam vanale numbrile helistage. Mulle võib helistada tööpäeviti kella üheksast viieni. Õhtul palun saatke parem sõnum. Aitäh! Tervitades Sergei',
  ),
  WritingTask(
    'Sa tahad minna eesti keele kursusele. Kirjuta kursuse korraldajale: miks sa tahad õppida, millal sulle sobib ja mida sa veel teada tahad.',
    'You want to take an Estonian course. Write to the organiser: why you want to learn, when it suits you and what else you want to know.',
    phrases: [
      ('Soovin registreeruda kursusele.', 'I would like to register for the course.'),
      ('Mul on eesti keelt vaja, sest …', 'I need Estonian because …'),
      ('Mulle sobivad …', '… suit me.'),
      ('Kas te oskate öelda, kui palju …?', 'Could you tell me how much …?'),
    ],
    sample:
        'Tere! Soovin registreeruda eesti keele kursusele. Mul on keelt vaja, sest töötan haiglas ja räägin iga päev patsientidega. Kevadel tahan teha B1-taseme eksami. Mulle sobivad kõige paremini esmaspäeva ja kolmapäeva õhtud pärast kella kuut. Kas te oskate öelda, kui palju kursus maksab ja millal see algab? Ootan teie vastust. Lugupidamisega Natalia Ivanova',
  ),
  WritingTask(
    'Sa ostsid internetist jope, aga see ei sobi sulle. Kirjuta poele: mida sa ostsid, mis on valesti ja mida sa soovid.',
    'You bought a jacket online but it does not suit you. Write to the shop: what you bought, what is wrong and what you want.',
    phrases: [
      ('Ostsin teie poest …', 'I bought … from your shop.'),
      ('Kahjuks on see mulle liiga väike.', 'Unfortunately it is too small for me.'),
      ('Kas ma saaksin selle ümber vahetada?', 'Could I exchange it?'),
      ('Soovin raha tagasi.', 'I would like my money back.'),
    ],
    sample:
        'Tere! Ostsin eelmisel nädalal teie poest musta jope. Eile jõudis pakk kohale. Kahjuks on jope mulle liiga väike, kuigi tellisin suuruse M. Ma ei ole jopet kandnud ja kõik sildid on alles. Kas ma saaksin selle suurema vastu vahetada? Kui suurust L ei ole, siis soovin raha tagasi. Palun kirjutage, kuidas ma jope tagasi saadan. Lugupidamisega Dmitri Orlov',
  ),
  WritingTask(
    'Su korteris on külm. Kirjuta omanikule: mis on katki, millal see algas ja millal sa kodus oled.',
    'Your flat is cold. Write to the landlord: what is broken, when it started and when you are at home.',
    phrases: [
      ('Mul on korteris probleem.', 'I have a problem in the flat.'),
      ('Radiaator ei tööta.', 'The radiator does not work.'),
      ('See algas …', 'It started …'),
      ('Kas te saaksite kellegi saata?', 'Could you send someone?'),
    ],
    sample:
        'Tere, härra Kask! Mul on korteris probleem. Magamistoas ei tööta radiaator ja toas on väga külm. See algas esmaspäeva õhtul. Köögis on kõik korras. Kas te saaksite kellegi saata, kes selle ära parandab? Ma olen kodus täna pärast kella viit ja homme terve päeva. Mul on väike laps, sellepärast on asi kiire. Tervitades Julia korterist 14',
  ),
  WritingTask(
    'Sa ei saa sõbraga kinno minna. Kirjuta talle sõnum: miks sa ei saa, mida sa pakud ja mida teha piletiga.',
    'You cannot go to the cinema with your friend. Write to them: why not, what you suggest and what to do with the ticket.',
    phrases: [
      ('Mul on väga kahju, aga …', 'I am very sorry, but …'),
      ('Pean täna kauem töötama.', 'I have to work longer today.'),
      ('Äkki lähme hoopis …?', 'Maybe we go … instead?'),
      ('Võid mu pileti … anda.', 'You can give my ticket to …'),
    ],
    sample:
        'Tere, Liis! Mul on väga kahju, aga ma ei saa täna õhtul kinno tulla. Kolleeg jäi haigeks ja ma pean kauem töötama. Võid mu pileti oma õele anda, talle meeldivad ju ka komöödiad. Raha ei ole vaja tagasi maksta. Äkki lähme laupäeval koos kohvikusse? Siis räägid mulle, milline film oli. Head vaatamist! Tervitades Kristina',
  ),
  WritingTask(
    'Laps on haige ja ei tule kooli. Kirjuta õpetajale: mis lapsel on, kui kaua ta puudub ja mida sa õpetajalt palud.',
    'Your child is ill and will not come to school. Write to the teacher: what is wrong, how long the child is away and what you ask of the teacher.',
    phrases: [
      ('Mu tütar on haige.', 'My daughter is ill.'),
      ('Tal on palavik ja köha.', 'She has a fever and a cough.'),
      ('Ta puudub kuni …', 'She will be away until …'),
      ('Palun saatke meile kodutööd.', 'Please send us the homework.'),
    ],
    sample:
        'Tere, õpetaja Saar! Mu tütar Sofia on haige ega saa täna kooli tulla. Tal on palavik ja tugev köha. Käisime eile arsti juures. Arst ütles, et ta peab reedeni kodus olema. Esmaspäeval tuleb ta jälle kooli. Kas te saaksite meile saata matemaatika ja eesti keele kodutööd? Siis ta saab natuke õppida. Suur aitäh! Lugupidamisega Tatjana Volkova',
  ),
  WritingTask(
    'Sinu koer on kadunud. Kirjuta kuulutus: milline koer on, kus ja millal ta kadus ning mida teha, kui keegi teda näeb.',
    'Your dog is missing. Write a notice: what the dog is like, where and when it got lost and what to do if someone sees it.',
    phrases: [
      ('Kadunud on …', '… is missing.'),
      ('Ta on väike ja pruun.', 'He is small and brown.'),
      ('Ta jooksis ära …', 'He ran away …'),
      ('Kui sa teda näed, siis palun …', 'If you see him, please …'),
    ],
    sample:
        'Kadunud on koer! Meie koer Muki jooksis eile õhtul kella seitsme ajal pargis ära. Ta on väike ja pruun ning tal on valged käpad. Kaelas on punane rihm. Muki on sõbralik, aga kardab autosid. Kui sa teda näed, siis palun ära jookse talle järele, vaid helista kohe numbril 5555 1234. Lapsed ootavad teda väga koju. Aitäh! Perekond Mets',
  ),
  WritingTask(
    'Sa korraldad majas koristuspäeva. Kirjuta naabritele teade: millal see on, mida tehakse ja mida kaasa võtta.',
    'You are organising a clean-up day in your building. Write to your neighbours: when it is, what will be done and what to bring.',
    phrases: [
      ('Laupäeval teeme … korda.', 'On Saturday we will tidy up …'),
      ('Alustame kell …', 'We start at …'),
      ('Palun võtke kaasa …', 'Please bring …'),
      ('Pärast joome koos kohvi.', 'Afterwards we will have coffee together.'),
    ],
    sample:
        'Head naabrid! Kevad on käes ja meie hoov vajab koristamist. Laupäeval, 18. aprillil teeme hoovi üheskoos korda. Alustame kell kümme. Korjame prügi, puhastame pingid ja istutame lilli. Palun võtke kaasa soojad riided ja töökindad. Kõik muu on meil olemas. Pärast tööd joome koos kohvi ja sööme kooki. Lapsed on ka oodatud! Tervitades Viktor korterist 3',
  ),
  WritingTask(
    'Sa unustasid koti kohvikusse. Kirjuta kohvikule: milline kott on, kuhu see jäi ja millal sa sellele järele saad tulla.',
    'You left your bag in a café. Write to the café: what the bag is like, where you left it and when you can collect it.',
    phrases: [
      ('Unustasin oma koti teie kohvikusse.', 'I left my bag in your café.'),
      ('Istusin akna juures.', 'I was sitting by the window.'),
      ('Kotis on …', 'In the bag there is …'),
      ('Saan sellele järele tulla …', 'I can come for it …'),
    ],
    sample:
        'Tere! Käisin täna teie kohvikus lõunat söömas ja unustasin sinna oma koti. Istusin akna juures väikese laua taga. Kott on must ja mitte väga suur. Kotis on raamat, prillid ja sinine sall. Kas keegi leidis selle? Kui jah, siis palun hoidke kotti enda juures. Saan sellele järele tulla homme hommikul kell kümme. Suur aitäh! Tervitades Aleksandra',
  ),
  WritingTask(
    'Kolleeg läheb pensionile. Kirjuta teistele kolleegidele sõnum: millal on pidu, mida kingiks osta ja kui palju raha on vaja.',
    'A colleague is retiring. Write to the other colleagues: when the party is, what to buy as a present and how much money is needed.',
    phrases: [
      ('… läheb pensionile.', '… is retiring.'),
      ('Teeme talle väikese peo.', 'We are giving her a small party.'),
      ('Ostame ühise kingituse.', 'We are buying a present together.'),
      ('Palun andke raha … kätte.', 'Please give the money to …'),
    ],
    sample:
        'Tere, head kolleegid! Meie Malle läheb kuu lõpus pensionile. Teeme talle reedel kell kolm köögis väikese peo. Mõtlesin, et ostame talle ühise kingituse. Mallele meeldib teater, sellepärast võiksime osta teatripiletid ja ilusad lilled. Kui igaüks annab kümme eurot, siis raha piisab. Palun tooge raha minu kätte hiljemalt kolmapäeval. Ärge Mallele midagi rääkige! Tervitades Oksana',
  ),
];

const letterTasks = <WritingTask>[
  WritingTask(
    'Kirjuta kiri sõbrale ja kutsu ta nädalavahetusel külla. Kirjuta, mida te koos teete.',
    'Write a letter to a friend inviting them to visit at the weekend. Say what you will do together.',
    phrases: [
      ('Kuidas sul läheb?', 'How are you?'),
      ('Tahan sind külla kutsuda.', 'I want to invite you to visit.'),
      ('Võiksime koos … minna.', 'We could go … together.'),
      ('Anna teada, kas sulle sobib.', 'Let me know if it suits you.'),
    ],
    sample:
        'Tere, Mari!\n\nKuidas sul läheb? Me ei ole ammu kohtunud ja ma igatsen sind. Tahan sind nädalavahetusel külla kutsuda.\n\nTule laupäeva hommikul rongiga, ma ootan sind jaamas. Kõigepealt sööme minu juures lõunat. Ma teen su lemmiksuppi. Pärast võiksime mere ääres jalutada, sest ilm tuleb ilus. Õhtul läheme kontserdile, mul on juba kaks piletit. Pühapäeval saame kaua magada ja siis koos turule minna.\n\nMul on külaliste jaoks eraldi tuba, nii et sul ei ole vaja midagi kaasa võtta. Võta ainult soojad riided, sest mere ääres on tuuline.\n\nAnna mulle palun reedeks teada, kas sulle sobib.\n\nOotan sind väga!\nAnna',
  ),
  WritingTask(
    'Kirjuta kiri sõbrale oma uuest töökohast. Kirjelda oma tööd ja kolleege.',
    'Write a letter to a friend about your new job. Describe the work and your colleagues.',
    phrases: [
      ('Mul on häid uudiseid!', 'I have good news!'),
      ('Töötan nüüd …', 'I now work …'),
      ('Minu tööpäev algab kell …', 'My working day starts at …'),
      ('Kolleegid on väga sõbralikud.', 'My colleagues are very friendly.'),
    ],
    sample:
        'Tere, Kristjan!\n\nAitäh kirja eest! Mul on häid uudiseid: leidsin uue töö. Töötan nüüd suures raamatupoes Tallinna kesklinnas.\n\nMinu tööpäev algab kell üheksa ja lõpeb kell kuus. Ma aitan kliente, panen uued raamatud riiulitele ja töötan mõnikord ka kassas. Kõige rohkem meeldib mulle inimestele raamatuid soovitada. Töö on huvitav, aga õhtuks olen väsinud, sest pean palju seisma.\n\nMul on viis kolleegi. Nad on sõbralikud ja aitavad mind, kui ma mõnda sõna ei tea. Kõige paremini saan läbi Piretiga. Me sööme iga päev koos lõunat ja räägime ainult eesti keeles.\n\nTule mulle poodi külla! Kuidas sinu tööl läheb?\n\nTervitades\nAleksei',
  ),
  WritingTask(
    'Kirjuta kiri sõbrale ja räägi oma viimasest reisist. Mis sulle meeldis ja mis mitte?',
    'Write a letter about your last trip. What did you like and what not?',
    phrases: [
      ('Käisin eelmisel kuul …', 'Last month I went to …'),
      ('Kõige rohkem meeldis mulle …', 'Most of all I liked …'),
      ('Mulle ei meeldinud, et …', 'I did not like that …'),
      ('Soovitan sul ka sinna minna.', 'I recommend you go there too.'),
    ],
    sample:
        'Tere, Jaan!\n\nKuidas sul läheb? Tulin just puhkuselt tagasi ja tahan sulle oma reisist rääkida. Käisin perega nädal aega Saaremaal.\n\nSõitsime sinna autoga ja siis laevaga. Elasime väikeses majas metsa lähedal. Iga päev käisime rattaga sõitmas ja ujumas. Kõige rohkem meeldis mulle Kuressaare vana loss. Ka toit oli väga hea, eriti värske kala ja kohalik leib.\n\nMulle ei meeldinud, et kaks päeva sadas vihma ja me istusime toas. Meie majas oli ka väga aeglane internet, aga lapsed mängisid sellepärast rohkem koos.\n\nSoovitan sul ka suvel sinna minna. Kus sina viimati käisid? Kirjuta mulle!\n\nTervitades\nMihhail',
  ),
  WritingTask(
    'Sa ei saa homme keeltekursusele tulla. Kirjuta õpetajale ja selgita, miks.',
    "You can't attend tomorrow's language course. Write to the teacher and explain why.",
    phrases: [
      ('Kahjuks ei saa ma homme tundi tulla.', 'Unfortunately I cannot come to class tomorrow.'),
      ('Põhjus on selles, et …', 'The reason is that …'),
      ('Kas te saaksite mulle saata …?', 'Could you send me …?'),
      ('Järgmisel korral olen kindlasti kohal.', 'I will definitely be there next time.'),
    ],
    sample:
        'Tere, õpetaja Tamm!\n\nKahjuks ei saa ma homme tundi tulla. Põhjus on selles, et mu ema tuleb Riiast külla. Tema rong jõuab Tallinna just sel ajal, kui meie tund algab. Ta ei räägi eesti keelt ega tunne linna, sellepärast pean ma jaama vastu minema.\n\nMul on väga kahju, sest teie tunnid on huvitavad ja ma ei taha midagi vahele jätta. Kas te saaksite mulle saata homse tunni materjalid ja kodutöö? Ma õpin nädalavahetusel kodus ja saadan teile harjutused esmaspäevaks.\n\nEelmise kodutöö panen sellele kirjale kaasa. Kui midagi on valesti, siis palun kirjutage mulle.\n\nJärgmisel korral olen kindlasti kohal.\n\nLugupidamisega\nLaura Ozola',
  ),
  WritingTask(
    'Kirjuta sõbrale oma uuest korterist. Kirjelda tube ja ümbruskonda.',
    'Write to a friend about your new flat. Describe the rooms and the neighbourhood.',
    phrases: [
      ('Kolisin uude korterisse.', 'I moved into a new flat.'),
      ('Korteris on … tuba.', 'The flat has … rooms.'),
      ('Maja kõrval on …', 'Next to the building there is …'),
      ('Kesklinna jõuab bussiga … minutiga.', 'It takes … minutes to the centre by bus.'),
    ],
    sample:
        'Tere, Tiina!\n\nLõpuks on mul aega sulle kirjutada. Kolisin kaks nädalat tagasi uude korterisse ja olen väga rahul.\n\nKorter on kolmandal korrusel. Seal on kaks tuba, köök ja vannituba. Elutuba on suur ja valge, sest seal on kaks akent. Magamistuba on väike, aga vaikne. Köögis on uus pliit ja ma küpsetan nüüd igal pühapäeval kooki. Kahjuks ei ole majas lifti.\n\nÜmbruskond meeldib mulle ka. Maja kõrval on park, kus ma hommikuti jooksen. Pood ja apteek on lähedal. Kesklinna jõuab bussiga kümne minutiga.\n\nMööblit on veel vähe, aga kohvi saab juba juua. Millal sa külla tuled?\n\nTervitades\nVera',
  ),
  WritingTask(
    'Sõber tahab eesti keelt õppida. Kirjuta talle, kuidas sina õpid ja mida sa soovitad.',
    'A friend wants to learn Estonian. Write how you learn and what you recommend.',
    phrases: [
      ('Mul on hea meel, et …', 'I am glad that …'),
      ('Mina õpin iga päev …', 'I study … every day.'),
      ('Alguses oli raske, aga …', 'At first it was hard, but …'),
      ('Soovitan sul …', 'I recommend that you …'),
    ],
    sample:
        'Tere, Igor!\n\nMul on hea meel, et sa tahad eesti keelt õppida. Mina alustasin aasta tagasi ja nüüd saan poes ja arsti juures juba hästi hakkama.\n\nMa õpin iga päev umbes pool tundi. Hommikul kordan bussis uusi sõnu ja õhtul teen harjutusi. Kaks korda nädalas käin kursusel. Alguses oli raske inimestest aru saada, aga siis hakkasin raadiot kuulama ja see aitas palju.\n\nSoovitan sul kohe alguses rääkida, ka siis, kui teed vigu. Eestlased on kannatlikud ja aitavad hea meelega. Ära õpi korraga liiga palju sõnu, parem on natuke iga päev.\n\nKui tahad, siis võime kord nädalas koos harjutada. Mis sa arvad?\n\nTervitades\nDiana',
  ),
  WritingTask(
    'Kirjuta sõbrale oma perest. Kirjelda pereliikmeid ja seda, mida te koos teete.',
    'Write to a friend about your family. Describe its members and what you do together.',
    phrases: [
      ('Meie peres on … inimest.', 'There are … people in our family.'),
      ('Mu abikaasa töötab …', 'My husband/wife works …'),
      ('Vabal ajal me …', 'In our free time we …'),
      ('Meil on alati lõbus.', 'We always have fun.'),
    ],
    sample:
        'Tere, Helen!\n\nKüsisid minu pere kohta. Kirjutan sulle hea meelega.\n\nMeie peres on neli inimest: mina, mu abikaasa Andrei ja kaks last. Andrei on 38-aastane ja töötab autojuhina. Ta on rahulik ja teeb väga head süüa. Tütar Alina on kümneaastane. Talle meeldib joonistada ja lugeda. Poeg Maksim on alles viieaastane ja käib lasteaias. Ta räägib eesti keelt paremini kui mina!\n\nTööpäevadel näeme üksteist vähe, sellepärast oleme nädalavahetusel alati koos. Talvel käime uisutamas ja suvel sõidame vanaema juurde maale. Pühapäeva õhtul mängime lauamänge ja siis on meil väga lõbus.\n\nKuidas sinu perel läheb? Saada mulle mõni pilt!\n\nTervitades\nSvetlana',
  ),
  WritingTask(
    'Sõber tuleb esimest korda Eestisse. Kirjuta talle, mida siin vaadata, mida süüa ja mida kaasa võtta.',
    'A friend is coming to Estonia for the first time. Write what to see, what to eat and what to bring.',
    phrases: [
      ('Mul on väga hea meel, et sa tuled!', 'I am so glad that you are coming!'),
      ('Kindlasti peab nägema …', 'You really have to see …'),
      ('Proovi kindlasti …', 'Be sure to try …'),
      ('Võta kaasa …', 'Bring …'),
    ],
    sample:
        'Tere, Paul!\n\nMul on väga hea meel, et sa suvel Eestisse tuled! Siin on palju huvitavat.\n\nKõigepealt näitan sulle Tallinna vanalinna. Seal on ilusad vanad majad, kirikud ja väikesed kohvikud. Teisel päeval võiksime sõita Lahemaale. See on rahvuspark mere ääres, kus on mets, raba ja vanad mõisad. Kui sul on rohkem aega, siis lähme ka Tartusse.\n\nToitudest proovi kindlasti musta leiba, kala ja kohukest. Kohuke on magus ja maitseb kõigile külalistele.\n\nVõta kaasa mugavad kingad, sest me kõnnime palju. Suvel on tavaliselt soe, aga õhtul võib olla jahe. Ka vihmajope on vajalik.\n\nMis kell su lennuk kohale jõuab? Tulen sulle vastu.\n\nTervitades\nElina',
  ),
  WritingTask(
    'Kirjuta sõbrale oma hobist. Millal sa alustasid, kui tihti sa sellega tegeled ja miks see sulle meeldib?',
    'Write to a friend about your hobby. When did you start, how often do you do it and why do you like it?',
    phrases: [
      ('Mul on uus hobi.', 'I have a new hobby.'),
      ('Alustasin … tagasi.', 'I started … ago.'),
      ('Käin trennis … korda nädalas.', 'I train … times a week.'),
      ('See aitab mul puhata.', 'It helps me relax.'),
    ],
    sample:
        'Tere, Karin!\n\nTahan sulle rääkida, et mul on uus hobi. Hakkasin laulma kooris!\n\nAlustasin pool aastat tagasi. Kolleeg kutsus mind kaasa ja alguses ma kartsin, sest ma ei ole kunagi teiste ees laulnud. Inimesed olid aga väga toredad. Nüüd käin kooris kaks korda nädalas, teisipäeval ja neljapäeval. Kodus harjutan ka natuke, aga ainult siis, kui naabrid ei maga.\n\nMulle meeldib laulmine, sest see aitab mul pärast tööd puhata. Ma õpin ka palju uusi eesti sõnu ja olen leidnud häid sõpru. Kevadel anname esimese kontserdi ja suvel läheme laulupeole.\n\nTule meid kuulama! Mis hobid sul praegu on?\n\nTervitades\nJelena',
  ),
  WritingTask(
    'Sul oli sünnipäev. Kirjuta sõbrale, kes ei saanud tulla, ja kirjelda pidu ning täna teda kingituse eest.',
    'It was your birthday. Write to a friend who could not come, describe the party and thank them for the present.',
    phrases: [
      ('Suur aitäh kingituse eest!', 'Thank you very much for the present!'),
      ('Kahju, et sa ei saanud tulla.', 'It is a pity you could not come.'),
      ('Meid oli kokku …', 'There were … of us.'),
      ('Loodan, et saame varsti kokku.', 'I hope we will meet soon.'),
    ],
    sample:
        'Tere, Andres!\n\nSuur aitäh ilusa raamatu eest! Alustasin juba lugemist ja see meeldib mulle väga. Kahju, et sa ei saanud peole tulla. Loodan, et oled nüüd terve.\n\nPidu oli laupäeval meie aias. Meid oli kokku viisteist inimest. Ilm oli soe ja päikeseline. Mu mees grillis liha ja õde küpsetas suure šokolaadikoogi. Pärast sööki mängisid lapsed palli ja täiskasvanud laulsid. Õhtul tegime lõkke ja rääkisime vanadest aegadest. Viimased külalised läksid koju alles kell üks.\n\nKõik küsisid sinu kohta ja saadavad sulle tervitusi. Jätsin sulle tüki kooki, aga lapsed sõid selle hommikul ära!\n\nLoodan, et saame varsti kokku.\n\nTervitades\nLjudmila',
  ),
  WritingTask(
    'Sa kavatsed autost loobuda ja hakata ühistranspordiga sõitma. Kirjuta sõbrale, miks sa nii otsustasid ja mis võib raske olla.',
    'You intend to give up your car and use public transport. Write to a friend why you decided this and what may be difficult.',
    phrases: [
      ('Otsustasin oma auto ära müüa.', 'I decided to sell my car.'),
      ('Ühest küljest … teisest küljest …', 'On the one hand … on the other hand …'),
      ('See on odavam ja parem loodusele.', 'It is cheaper and better for nature.'),
      ('Mida sina sellest arvad?', 'What do you think about it?'),
    ],
    sample:
        'Tere, Rein!\n\nMul on sulle üllatus: otsustasin oma auto ära müüa! Alates järgmisest kuust sõidan ainult bussi ja rongiga.\n\nMul on selleks mitu põhjust. Auto on vana ja läheb tihti katki. Bensiin ja parkimine on kallid. Bussis saan hommikul raamatut lugeda või eesti keele sõnu korrata. Ühistransport on ka loodusele parem.\n\nMuidugi ma natuke kardan. Talvel ei ole peatuses külmaga mõnus oodata ja vanemate juurde maale sõidab buss ainult kaks korda päevas. Ka suurte kottidega on raske poest koju tulla. Võib-olla ostan endale kevadel jalgratta.\n\nMida sina sellest arvad? Kas sa saaksid ilma autota elada?\n\nTervitades\nRoman',
  ),
  WritingTask(
    'Kirjuta sõbrale, kuidas sa jõule või mõnda teist püha tähistad. Mida sa teed ja mida sa sööd?',
    'Write to a friend how you celebrate Christmas or another holiday. What do you do and what do you eat?',
    phrases: [
      ('Varsti on jõulud.', 'It will soon be Christmas.'),
      ('Meie peres on kombeks …', 'In our family it is the custom to …'),
      ('Laual on alati …', 'There is always … on the table.'),
      ('Häid jõule!', 'Merry Christmas!'),
    ],
    sample:
        'Tere, Katrin!\n\nVarsti on jõulud ja ma tahan sulle rääkida, kuidas meie neid tähistame.\n\nMeie peres algavad jõulud 24. detsembri õhtul. Päeval koristame kodu ja toome lastega kuuse tuppa. Lapsed ehivad kuuse ja mina teen süüa. Laual on alati kala, kartulisalat ja piparkoogid. Sellel aastal teen esimest korda ka hapukapsast ja verivorsti, sest kolleeg andis mulle hea retsepti.\n\nPärast sööki laulame ja jagame kingitusi. Hiljem helistame sugulastele, kes elavad kaugel. Järgmisel päeval me ei tee midagi, vaid puhkame ja vaatame vanu filme.\n\nKuidas teie jõule tähistate? Mis on teie laual?\n\nHäid jõule sulle ja su perele!\n\nTervitades\nMarina',
  ),
  WritingTask(
    'Sa tahad tervislikumalt elada. Kirjuta sõbrale, mida sa muudad, mis on raske ja kutsu ta kaasa.',
    'You want to live more healthily. Write to a friend what you are changing, what is hard, and invite them to join in.',
    phrases: [
      ('Otsustasin oma elu muuta.', 'I decided to change my life.'),
      ('Söön nüüd rohkem …', 'I now eat more …'),
      ('Kõige raskem on …', 'The hardest thing is …'),
      ('Kas sa tahad kaasa lüüa?', 'Do you want to join in?'),
    ],
    sample:
        'Tere, Toomas!\n\nKäisin eelmisel nädalal arsti juures. Ta ütles, et olen terve, aga liigun liiga vähe. Sellepärast otsustasin oma elu muuta.\n\nSöön nüüd rohkem köögivilju ja joon palju vett. Tööle lähen jalgsi, mitte bussiga. Kolm korda nädalas käin õhtul jooksmas. Ka magama lähen varem, juba enne kella üheteistkümmet. Tunnen juba, et mul on rohkem energiat.\n\nKõige raskem on maiustustest loobuda. Kolleegid toovad tihti tööle kooki ja siis pean ma tugev olema! Ka vihmaga ei taha ma õue minna.\n\nKoos on lihtsam. Kas sa tahad minuga jooksma tulla? Saaksime kohtuda laupäeval kell kümme pargis.\n\nOotan su vastust!\n\nTervitades\nPjotr',
  ),
  WritingTask(
    'Sa käisid toredal kontserdil, teatris või kinos. Kirjuta sõbrale, mida sa nägid, kellega sa käisid ja kas sa soovitad seda.',
    'You went to a nice concert, play or film. Write to a friend what you saw, who you went with and whether you recommend it.',
    phrases: [
      ('Käisin eile …', 'Yesterday I went to …'),
      ('Lugu räägib …', 'The story is about …'),
      ('Eriti hästi mängis …', '… acted especially well.'),
      ('Soovitan soojalt!', 'I warmly recommend it!'),
    ],
    sample:
        'Tere, Sirje!\n\nKäisin eile õhtul teatris ja pean sulle sellest kirjutama! See oli minu esimene kord eesti teatris.\n\nLäksin sinna koos oma naabri Annega. Tema ostis piletid juba kuu aega tagasi. Vaatasime komöödiat. Lugu räägib perest, kes võidab palju raha, aga ei oska sellega midagi teha. Eriti hästi mängis vanaema osa, kogu saal naeris. Ma ei saanud igast sõnast aru, aga loost sain küll.\n\nMulle meeldisid ka muusika ja värvilised riided. Ainult toolid olid natuke kõvad ja saalis oli palav. Pärast läksime kohvikusse ja rääkisime etendusest kaua.\n\nSoovitan soojalt! Järgmine etendus on kahe nädala pärast. Kas lähme koos?\n\nTervitades\nGalina',
  ),
  WritingTask(
    'Kirjuta sõbrale oma kodulinnast. Kus see asub, mida seal teha saab ja mis on viimastel aastatel muutunud?',
    'Write to a friend about your home town. Where is it, what can you do there and what has changed in recent years?',
    phrases: [
      ('Minu kodulinn asub …', 'My home town is …'),
      ('Seal elab umbes … inimest.', 'About … people live there.'),
      ('Viimastel aastatel on …', 'In recent years …'),
      ('Vanasti oli seal …', 'In the past there was … there.'),
    ],
    sample:
        'Tere, Maarja!\n\nKüsisid, kust ma pärit olen. Minu kodulinn on Narva. See asub Eesti idaosas jõe ääres. Seal elab umbes viiskümmend tuhat inimest.\n\nKõige tuntum koht on vana linnus. Suvel toimuvad seal kontserdid. Mulle meeldib ka jõe ääres jalutada ja vahel sõidame Narva-Jõesuusse ujuma, sest seal on pikk ja ilus rand.\n\nViimastel aastatel on linn palju muutunud. Jõe äärde ehitati uus tee, kus saab joosta ja rattaga sõita. Kesklinnas on nüüd kaasaegne kolledž, kus õpib palju noori. Vanasti oli linnas rohkem tehaseid, aga täna otsivad paljud tööd mujalt.\n\nTule suvel minuga kaasa, siis näitan sulle kõike! Milline on sinu kodulinn?\n\nTervitades\nArtur',
  ),
  WritingTask(
    'Sa tahad võtta koera või kassi. Kirjuta sõbrale, kellel on loom: miks sa looma tahad, mis sind muretseb ja küsi nõu.',
    'You want to get a dog or a cat. Write to a friend who has a pet: why you want one, what worries you, and ask for advice.',
    phrases: [
      ('Mõtlen koera võtmisest.', 'I am thinking of getting a dog.'),
      ('Mind muretseb, et …', 'What worries me is that …'),
      ('Sina tead sellest rohkem.', 'You know more about it.'),
      ('Mida sa mulle soovitad?', 'What do you advise me?'),
    ],
    sample:
        'Tere, Kaidi!\n\nKuidas sinu koer elab? Kirjutan sulle, sest vajan nõu. Meie pere tahab ka looma võtta, aga me ei tea veel, kas koera või kassi.\n\nLapsed tahavad väga koera. Nad lubavad temaga iga päev jalutada. Ka mina arvan, et koer on hea sõber ja siis liiguksime kõik rohkem. Samal ajal ma natuke kardan. Oleme mehega päeval tööl ja koer peaks mitu tundi üksi olema. Meie korter ei ole ka suur. Kass on iseseisvam, aga pojal on kasside vastu allergia.\n\nSina tead loomadest palju rohkem. Kui palju läheb koer kuus maksma? Kas väike koer sobib korterisse? Mida sa mulle soovitad?\n\nOotan su vastust!\n\nTervitades\nNina',
  ),
];
