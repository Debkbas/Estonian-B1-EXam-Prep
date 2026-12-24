/// Rada's own writing tasks in the official form (harno.ee): a message of
/// about 50 words with three points to cover, and a letter of about 100.
library;

typedef WritingTask = (String et, String en);

const messageTasks = <WritingTask>[
  (
    'Sa jääd homme tööle hiljaks. Kirjuta ülemusele sõnum: miks sa hiljaks jääd, millal sa tuled ja mida sa enne teed.',
    'You will be late for work tomorrow. Write to your boss: why, when you will arrive and what you do first.'
  ),
  (
    'Sul on pühapäeval sünnipäev. Kirjuta naabrile sõnum: millal pidu algab, kui kaua see kestab ja miks võib natuke lärmi olla.',
    'Your birthday is on Sunday. Write to your neighbour: when the party starts, how long it lasts and why it may be a little loud.'
  ),
  (
    'Sa leidsid trepikojast võtmed. Kirjuta naabritele teade: millised võtmed need on, kust sa need leidsid ja kuidas sinuga ühendust võtta.',
    'You found keys in the stairwell. Write a notice to your neighbours: what the keys look like, where you found them and how to reach you.'
  ),
  (
    'Sa ei saa täna arsti juurde minna. Kirjuta perearstikeskusele: miks sa ei saa tulla, millal sa sooviksid uut aega ja mis on sinu telefoninumber.',
    'You cannot go to the doctor today. Write to the surgery: why, when you would like a new appointment and your phone number.'
  ),
  (
    'Sa müüd oma vana jalgratast. Kirjuta kuulutus: milline ratas on, kui palju see maksab ja kuidas sinuga ühendust võtta.',
    'You are selling your old bicycle. Write an advertisement: what it is like, the price and how to reach you.'
  ),
];

const letterTasks = <WritingTask>[
  (
    'Kirjuta kiri sõbrale ja kutsu ta nädalavahetusel külla. Kirjuta, mida te koos teete.',
    'Write a letter to a friend inviting them to visit at the weekend. Say what you will do together.'
  ),
  (
    'Kirjuta kiri sõbrale oma uuest töökohast. Kirjelda oma tööd ja kolleege.',
    'Write a letter to a friend about your new job. Describe the work and your colleagues.'
  ),
  (
    'Kirjuta kiri sõbrale ja räägi oma viimasest reisist. Mis sulle meeldis ja mis mitte?',
    'Write a letter about your last trip. What did you like and what not?'
  ),
  (
    'Sa ei saa homme keeltekursusele tulla. Kirjuta õpetajale ja selgita, miks.',
    "You can't attend tomorrow's language course. Write to the teacher and explain why."
  ),
  (
    'Kirjuta sõbrale oma uuest korterist. Kirjelda tube ja ümbruskonda.',
    'Write to a friend about your new flat. Describe the rooms and the neighbourhood.'
  ),
];
