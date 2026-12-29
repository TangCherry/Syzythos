// rewardType: xp, gift, pending_dm o none.
// xp puede ser una cantidad, un arreglo de cantidades condicionadas, "tbd" o null.
window.MUSCULES_CHALLENGES = [
  {
    id: 'abrazo',
    name: 'Abrazo',
    image: 'assets/challenges/tarjetas/abrazo.png',
    description: '¿Uh?',
    objective: 'Abraza a alguien sin darle explicaciones.',
    rewardType: 'xp',
    xp: 100,
    rewardDescription: '100 xp'
  },
  {
    id: 'animal-random',
    name: 'Animal random',
    image: 'assets/challenges/tarjetas/animal-random.png',
    description: 'Animal random!',
    objective: 'Elige un animal para mí y yo uno para ti; imítalo durante 10 minutos.',
    rewardType: 'xp',
    xp: 500,
    rewardDescription: '500 de xp'
  },
  {
    id: 'baile',
    name: 'Baile',
    image: 'assets/challenges/tarjetas/baile.png',
    description: 'Bailale',
    objective: 'Al finalizar bici parate frente al espejo y mandame un video de 15 segundos bailando.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: “Lo que tú quieras, yo ya gané”.'
  },
  {
    id: 'batman',
    name: '¿Quién serás hoy?',
    image: 'assets/challenges/tarjetas/batman.png',
    description: '¿Quién serás hoy?',
    objective: 'Batman, Pirata, Anciano o Mago.',
    rewardType: 'xp',
    xp: 200,
    rewardDescription: '200 xp'
  },
  {
    id: 'blushed',
    name: 'Blushed',
    image: 'assets/challenges/tarjetas/blushed.png',
    description: '*blushed*',
    objective: 'Tienes 3 minutos para hacerme sonrojar.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: “Si lo logras... ya me hiciste sonrojar, ¿Qué más quieres de mí?”.'
  },
  {
    id: 'cancion',
    name: 'Canción',
    image: 'assets/challenges/tarjetas/cancion.png',
    description: 'Canta la canción que te mande la DM.',
    objective: '60 segundos de canción.',
    rewardType: 'xp',
    xp: 100,
    rewardDescription: '+100 xp'
  },
  {
    id: 'chiste-malo',
    name: 'Not funny',
    image: 'assets/challenges/tarjetas/chiste-malo.png',
    description: 'Not funny',
    objective: 'Cuéntame un chiste malo y hazme reír.',
    rewardType: 'xp',
    xp: 'tbd',
    rewardDescription: 'Dependiendo del chiste es el xp que te daré.'
  },
  {
    id: 'combo-breaker',
    name: 'Combo breaker',
    image: 'assets/challenges/tarjetas/combo-breaker.png',
    description: 'Co-co-co combo breaker',
    objective: 'Completa los tres retos: trabalenguas que te dé la DM; canta el coro de una canción; brinca cambiando de pie por 1 minuto.',
    rewardType: 'xp',
    xp: 500,
    rewardDescription: '500 xp'
  },
  {
    id: 'comercial',
    name: 'Freestyle',
    image: 'assets/challenges/tarjetas/comercial.png',
    description: 'Freestyle',
    objective: 'Improvisa un comercial con lo que te señale.',
    rewardType: 'xp',
    xp: 200,
    rewardDescription: '200 xp'
  },
  {
    id: 'comprame-algo',
    name: '¿Me lo compras?',
    image: 'assets/challenges/tarjetas/comprame-algo.png',
    description: '¿Me lo compras?',
    objective: 'Dependiendo de dónde estemos, te pediré que me compres algo.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: “No puedes ganar todo tu”.'
  },
  {
    id: 'cuchara',
    name: 'Cucharas only',
    image: 'assets/challenges/tarjetas/cuchara.png',
    description: 'Cucharas only',
    objective: 'Come todo el día solo con cucharas.',
    rewardType: 'xp',
    xp: 150,
    rewardDescription: '150 xp'
  },
  {
    id: 'dibujo',
    name: 'Dibujo',
    image: 'assets/challenges/tarjetas/dibujo.png',
    description: 'Es... hermosoooooo',
    objective: 'Dibújame como una de tus gatitas francesas.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: “Tu recompensa dependerá del dibujo”.'
  },
  {
    id: 'epic-voice',
    name: 'Voz épica',
    image: 'assets/challenges/tarjetas/epic-voice.png',
    description: 'Habla con voz épica',
    objective: 'Durante 10 minutos debes de hablar así.',
    rewardType: 'xp',
    xp: 50,
    rewardDescription: '50 xp'
  },
  {
    id: 'equilibrio',
    name: 'Equilibrio',
    image: 'assets/challenges/tarjetas/equilibrio.png',
    description: 'Sé un flamingo pero no Doflamingo.',
    objective: 'Mantente en 1 pie sin perder el equilibrio por 2 minutos.',
    rewardType: 'gift',
    xp: null,
    rewardDescription: 'Dejaré que me cargues.'
  },
  {
    id: 'foto',
    name: 'Foto',
    image: 'assets/challenges/tarjetas/foto.png',
    description: 'Cute!',
    objective: '¿Nos tomamos una foto así?',
    rewardType: 'gift',
    xp: null,
    rewardDescription: 'La foto será el premio.'
  },
  {
    id: 'girly-pose',
    name: 'Girly pose',
    image: 'assets/challenges/tarjetas/girly-pose.png',
    description: 'Brrrmmm',
    objective: 'Haz una pose cute girly nya en la moto.',
    rewardType: 'xp',
    xp: 150,
    rewardDescription: 'Te tomaré una foto y 150 de xp.'
  },
  {
    id: 'hechizo',
    name: 'Hechizo',
    image: 'assets/challenges/tarjetas/hechizo.png',
    description: 'Hmmm',
    objective: 'Rápido, inventa un hechizo ahorita.',
    rewardType: 'xp',
    xp: 'tbd',
    rewardDescription: 'Dependiendo de si me gusta es el xp que te daré.'
  },
  {
    id: 'jojo-pose',
    name: 'Epic pose',
    image: 'assets/challenges/tarjetas/jojo-pose.png',
    description: 'Epic pose',
    objective: 'Haz la pose de la tarjeta y déjame tomarte una foto.',
    rewardType: 'gift',
    xp: null,
    rewardDescription: 'Una foto épica, dah.'
  },
  {
    id: 'kaiju',
    name: 'Rugido',
    image: 'assets/challenges/tarjetas/kaiju.png',
    description: 'Roaaaaaar!!!',
    objective: 'Dame el rugido máaaaas épico de la vida.',
    rewardType: 'xp',
    xp: 'tbd',
    rewardDescription: 'Te daré xp dependiendo de lo épico que sea tu rugido.'
  },
  {
    id: 'lectura-dramatica',
    name: 'Lectura dramática',
    image: 'assets/challenges/tarjetas/lectura.png',
    description: 'Lectura dramática',
    objective: 'Te daré a leer algo y debes de leerlo de manera dramática.',
    rewardType: 'xp',
    xp: 100,
    rewardDescription: '100 xp'
  },
  {
    id: 'lento',
    name: 'Cámara lenta',
    image: 'assets/challenges/tarjetas/lento.png',
    description: 'Cámara lenta',
    objective: 'Durante 5 minutos haz todo en cámara lenta.',
    rewardType: 'xp',
    xp: 80,
    rewardDescription: '80 xp'
  },
  {
    id: 'lobo',
    name: 'Lobo',
    image: 'assets/challenges/tarjetas/lobo.png',
    description: 'Que bonito lobito',
    objective: '¡Rápido, aúlla 5 veces ahorita! Obvio en voz alta.',
    rewardType: 'xp',
    xp: 200,
    rewardDescription: '200 xp'
  },
  {
    id: 'mago',
    name: 'Mago',
    image: 'assets/challenges/tarjetas/mago.png',
    description: '¡Whoosh!',
    objective: 'Te haré una serie de preguntas y debes de responderme como el mago más sabio del mundo.',
    rewardType: 'xp',
    xp: 100,
    rewardDescription: '100 xp'
  },
  {
    id: 'maquillaje',
    name: 'Maquillaje',
    image: 'assets/challenges/tarjetas/maquillaje.png',
    description: 'Qué chica tan linda',
    objective: '¿Me dejas maquillarte?',
    rewardType: 'xp',
    xp: [100, 300],
    rewardDescription: '100 xp por pestañas enchinadas; 300 xp si te puedo poner rímel.'
  },
  {
    id: 'miau',
    name: '¿Miau?',
    image: 'assets/challenges/tarjetas/miau.png',
    description: '¿Miau?',
    objective: 'Dime 5 cartas que recuerdes del juego.',
    rewardType: 'gift',
    xp: null,
    rewardDescription: 'Te maullaré al oído.'
  },
  {
    id: 'moco',
    name: 'Ew',
    image: 'assets/challenges/tarjetas/moco.png',
    description: 'Ew',
    objective: 'Sácate un moco y hay que verlo.',
    rewardType: 'xp',
    xp: 50,
    rewardDescription: '50 xp y que me hagas reír.'
  },
  {
    id: 'musculos',
    name: 'Músculos',
    image: 'assets/challenges/tarjetas/musculos.png',
    description: 'Muéstrame esos músculos',
    objective: 'Quítate la playera y muéstrame que tienes.',
    rewardType: 'none',
    xp: null,
    rewardDescription: 'Tu no ganas nada, yo sí.'
  },
  {
    id: 'neo-ego',
    name: 'Noe Ego',
    image: 'assets/challenges/tarjetas/neo-ego.png',
    description: 'Noe Ego',
    objective: 'Háblame de lo que estamos comiendo como si fueras un crítico de comida.',
    rewardType: 'xp',
    xp: 150,
    rewardDescription: '150 xp'
  },
  {
    id: 'opening',
    name: 'Opening',
    image: 'assets/challenges/tarjetas/opening.png',
    description: 'Chalaaaaaa',
    objective: 'Tararea un opening y yo debo de adivinarlo.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: “Si no lo logro, dime qué quieres que haga”.'
  },
  {
    id: 'pasarela',
    name: 'Pasarela',
    image: 'assets/challenges/tarjetas/pasarela.png',
    description: 'Camina como en pasarela',
    objective: 'Modélame así...',
    rewardType: 'xp',
    xp: 150,
    rewardDescription: '150 xp'
  },
  {
    id: 'pedito',
    name: 'Pedito',
    image: 'assets/challenges/tarjetas/pedito.png',
    description: 'Guaaaaacala',
    objective: 'Échate un pedito, ahorita y que se oiga.',
    rewardType: 'xp',
    xp: 500,
    rewardDescription: '500 xp'
  },
  {
    id: 'perico',
    name: 'Perico',
    image: 'assets/challenges/tarjetas/perico.png',
    description: 'Repitooo',
    objective: 'Durante 3 minutos debes de repetir lo que digo.',
    rewardType: 'xp',
    xp: 200,
    rewardDescription: '200 xp'
  },
  {
    id: 'playera',
    name: 'Chueco',
    image: 'assets/challenges/tarjetas/playera.png',
    description: 'Chueco',
    objective: 'Usa la playera al revés todo el día.',
    rewardType: 'xp',
    xp: 150,
    rewardDescription: '150 xp'
  },
  {
    id: 'proteina',
    name: 'Proteína',
    image: 'assets/challenges/tarjetas/proteina.png',
    description: 'Proteína...',
    objective: 'Por hoy, cada vez que escuches “proteína” debes de hacer una pose.',
    rewardType: 'xp',
    xp: 1000,
    rewardDescription: '1,000 xp'
  },
  {
    id: 'reto-a-la-dm',
    name: 'Aprovecha el bug',
    image: 'assets/challenges/tarjetas/reto-a-la-dm.png',
    description: 'Aprovecha el bug',
    objective: 'Es tu momento... ponme un reto a mí.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: “Tú eliges tu recompensa”.'
  },
  {
    id: 'reto-improvisado',
    name: 'La DM decide',
    image: 'assets/challenges/tarjetas/reto-improvisado.png',
    description: 'La DM decide',
    objective: 'Ahorita pienso un reto, dame un momento.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: “Tú eliges tu recompensa”.'
  },
  {
    id: 'robot',
    name: 'Noe.exe',
    image: 'assets/challenges/tarjetas/robot.png',
    description: 'Noe.exe',
    objective: 'Serás un robot por el día de hoy.',
    rewardType: 'xp',
    xp: 800,
    rewardDescription: '800 xp'
  },
  {
    id: 'ropa-interior',
    name: 'Ropa interior',
    image: 'assets/challenges/tarjetas/ropa-interior.png',
    description: 'Ropa interior',
    objective: 'Usa mi ropa interior por todo el día.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: la tarjeta no indica una recompensa.'
  },
  {
    id: 'selfie',
    name: 'Selfie time!',
    image: 'assets/challenges/tarjetas/selfie.png',
    description: 'Selfie time!',
    objective: 'Sube una selfie tuya a historias: sonriendo, guiñando el ojo o posando con algo.',
    rewardType: 'xp',
    xp: 'tbd',
    xpRange: { min: 100, max: 300 },
    rewardDescription: '100 a 300 xp; la DM decide.'
  },
  {
    id: 'senalamiento',
    name: 'Un señalamiento',
    image: 'assets/challenges/tarjetas/senalamiento.png',
    description: 'Un señalamiento!',
    objective: 'Tómate fotos con cada señalamiento que veas y me las pasas.',
    rewardType: 'pending_dm',
    xp: null,
    rewardDescription: 'Pendiente de la DM: “Yo haré lo mismo”.'
  },
  {
    id: 'sin-reir',
    name: 'Sin reír',
    image: 'assets/challenges/tarjetas/sin-reir.png',
    description: 'La que más va a sufrir soy yo.',
    objective: 'No puedes reírte ni sonreír por 15 minutos.',
    rewardType: 'gift',
    xp: null,
    rewardDescription: 'Uno de cada tipo de beso que existe (19, por si lo olvidaste).'
  },
  {
    id: 'tennis',
    name: 'Equivocados',
    image: 'assets/challenges/tarjetas/tennis.png',
    description: 'Equivocados',
    objective: 'Usemos tennis disparejos. Y sí, ambos.',
    rewardType: 'xp',
    xp: 300,
    rewardDescription: '300 xp'
  },
  {
    id: 'vaca',
    name: 'Vaca',
    image: 'assets/challenges/tarjetas/vaca.png',
    description: 'Nuuuuuue',
    objective: 'Hoy, cada que digan tu nombre debes de mugir.',
    rewardType: 'xp',
    xp: 200,
    rewardDescription: '200 xp'
  },
  {
    id: 'verdades',
    name: '¿Será...?',
    image: 'assets/challenges/tarjetas/verdades.png',
    description: '¿Será...?',
    objective: 'Dame dos mentiras y una verdad y debo de adivinar.',
    rewardType: 'xp',
    xp: [200, 5],
    rewardDescription: '200 de xp si ganas; 5 de xp si yo gano.'
  },
  {
    id: 'verguenza',
    name: 'Qué guerguenza',
    image: 'assets/challenges/tarjetas/verguenza.png',
    description: 'Qué guerguenza',
    objective: 'Cuéntame algo súper vergonzoso que te haya pasado.',
    rewardType: 'xp',
    xp: 100,
    rewardDescription: '100 xp y ven, te doy un abrazo.'
  }
];
