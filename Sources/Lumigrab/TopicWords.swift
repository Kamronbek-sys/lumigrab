import Foundation

/// What is searched for, in the languages most videos on YouTube are in. These are words to search with, not texts of the app:
/// the names people see ("tp.space") are in the language files.
enum TopicWords {
    static let languages = ["uz", "en", "ru", "es", "pt", "fr", "de", "tr", "ar", "hi", "ja", "ko"]

    /// "# group" begins a group, in the order the groups and their parts stand in the window: first what one needs every day,
    /// then what one learns, then what one enjoys. The first line of each is the group as a whole. {} is the name of a country.
    static let table = """
    # news
    news | yangiliklar | news today | новости сегодня | noticias de hoy | notícias de hoje | actualités du jour | Nachrichten heute | son dakika haberleri | أخبار اليوم | आज की ताजा खबर | 最新ニュース | 오늘 뉴스
    country | {} yangiliklari | {} news | {} новости | {} noticias | {} notícias | {} actualités | {} Nachrichten | {} haberleri | {} أخبار | {} समाचार | {} ニュース | {} 뉴스
    world | dunyo yangiliklari | world news | мировые новости | noticias internacionales | notícias internacionais | actualité internationale | Weltnachrichten | dünya haberleri | أخبار العالم | विश्व समाचार | 国際ニュース | 국제 뉴스
    live | jonli efir yangiliklar | news live | новости прямой эфир | noticias en vivo | notícias ao vivo | info en direct | Nachrichten live | canlı haber | أخبار مباشر | लाइव न्यूज़ | ニュース ライブ | 뉴스 라이브
    politics | siyosat yangiliklari | politics news | политика новости | política noticias | política notícias | politique actualité | Politik Nachrichten | siyaset haberleri | أخبار السياسة | राजनीति समाचार | 政治 ニュース | 정치 뉴스
    economy | iqtisodiyot yangiliklari | economy news | экономика новости | economía noticias | economia notícias | économie actualité | Wirtschaft Nachrichten | ekonomi haberleri | أخبار الاقتصاد | अर्थव्यवस्था समाचार | 経済 ニュース | 경제 뉴스
    incidents | hodisalar yangiliklari | breaking news accident | происшествия сегодня | sucesos hoy | acidentes hoje | faits divers | Unfall Polizei Nachrichten | kaza haberleri | أخبار الحوادث | हादसा समाचार | 事件 事故 ニュース | 사건사고 뉴스
    technews | texnologiya yangiliklari | tech news | новости технологий | noticias de tecnología | notícias de tecnologia | actualité tech | Technik News | teknoloji haberleri | أخبار التكنولوجيا | टेक न्यूज़ | テクノロジー ニュース | 기술 뉴스
    sportnews | sport yangiliklari | sports news | новости спорта | noticias deportivas | notícias do esporte | actualité sportive | Sport Nachrichten | spor haberleri | أخبار الرياضة | खेल समाचार | スポーツニュース | 스포츠 뉴스
    culture | madaniyat yangiliklari | culture news | новости культуры | noticias cultura | notícias cultura | actualité culturelle | Kultur Nachrichten | kültür sanat haberleri | أخبار الثقافة | संस्कृति समाचार | 文化 ニュース | 문화 뉴스
    weather | ob havo | weather forecast | прогноз погоды | pronóstico del tiempo | previsão do tempo | météo prévisions | Wettervorhersage | hava durumu | حالة الطقس | मौसम समाचार | 天気予報 | 날씨 예보
    analysis | siyosiy tahlil | news analysis | аналитика новости | análisis de la actualidad | análise política | analyse géopolitique | Analyse Politik | gündem analiz | تحليل سياسي | समाचार विश्लेषण | ニュース解説 | 시사 분석

    # life
    life | foydali maslahatlar | useful life tips | полезные советы | consejos útiles | dicas úteis | astuces du quotidien | nützliche Alltagstipps | faydalı bilgiler | نصائح مفيدة | उपयोगी टिप्स | 生活の知恵 | 생활 꿀팁
    health | salomatlik shifokor maslahati | health advice doctor | здоровье советы врача | consejos de salud médico | dicas de saúde médico | conseils santé médecin | Gesundheit Arzt Tipps | sağlık doktor tavsiyeleri | نصائح صحية طبيب | सेहत डॉक्टर सलाह | 健康 医師 解説 | 건강 의사 조언
    food | pazandachilik retsept | cooking recipe | рецепты приготовления | recetas de cocina | receitas fáceis | recette de cuisine | Rezept kochen | yemek tarifi | وصفات طبخ | खाना बनाने की रेसिपी | 料理 レシピ | 요리 레시피
    home | uy tozalash tartib | home organization cleaning | уборка и порядок дома | limpieza y orden del hogar | organização da casa | rangement maison | Haushalt Ordnung Tipps | ev düzeni temizlik | تنظيف وترتيب المنزل | घर की सफाई टिप्स | 収納 片付け | 집 정리 청소
    diy | o'z qo'lingiz bilan | DIY repair | своими руками ремонт | hazlo tú mismo reparación | faça você mesmo reforma | bricolage | selber machen Heimwerken | kendin yap tamir | اصنعها بنفسك إصلاح | DIY मरम्मत | DIY 修理 | DIY 수리
    garden | bog'dorchilik tomorqa | gardening | сад и огород | jardinería huerto | jardinagem horta | jardinage potager | Garten Gemüse anbauen | bahçe işleri | زراعة الحديقة | बागवानी | 家庭菜園 | 텃밭 가꾸기
    family | bola tarbiyasi | parenting advice | воспитание детей | crianza de los hijos | educação dos filhos | éducation des enfants | Kindererziehung | çocuk eğitimi aile | تربية الأطفال | बच्चों की परवरिश | 子育て | 육아 조언
    mind | psixologiya | psychology | психология | psicología | psicologia | psychologie | Psychologie | psikoloji | علم النفس | मनोविज्ञान | 心理学 | 심리학
    money | shaxsiy moliya pul | personal finance | личные финансы | finanzas personales | finanças pessoais | finances personnelles | Finanzen Geld sparen | kişisel finans | إدارة المال الشخصي | पैसे बचाने के तरीके | お金 節約 | 재테크 절약
    work | ish topish kasb | career advice job interview | карьера собеседование | consejos entrevista de trabajo | carreira entrevista de emprego | conseils carrière entretien | Karriere Bewerbung Tipps | kariyer iş görüşmesi | نصائح وظيفة مقابلة عمل | करियर इंटरव्यू टिप्स | 転職 面接 | 취업 면접
    style | go'zallik sirlari kiyinish | beauty and style tips | красота и стиль | belleza y moda | beleza e moda | beauté et mode | Beauty Mode Tipps | güzellik moda | جمال وأناقة | ब्यूटी फैशन टिप्स | 美容 ファッション | 뷰티 패션
    cars | avtomobil sharhi | car review | обзор автомобиля | prueba de coches | avaliação de carros | essai voiture | Auto Test | araba inceleme | تجربة سيارة | कार रिव्यू | 車 レビュー | 자동차 리뷰
    travel | sayohat | travel guide | путешествия | guía de viaje | guia de viagem | guide de voyage | Reise Doku | gezi rehberi | سفر وسياحة | यात्रा व्लॉग | 旅行 | 여행
    pets | uy hayvonlari | pets care | домашние животные | mascotas cuidados | animais de estimação | animaux de compagnie | Haustiere | evcil hayvanlar | حيوانات أليفة | पालतू जानवर | ペット | 반려동물

    # science
    science | ilm fan | science documentary | наука | ciencia | ciência | science documentaire | Wissenschaft Doku | bilim | علوم | विज्ञान | 科学 | 과학
    space | koinot | space universe | космос | espacio universo | espaço universo | espace univers | Weltraum | uzay | الفضاء الكون | अंतरिक्ष | 宇宙 | 우주
    nature | yer tabiat | earth nature documentary | природа земля | naturaleza documental | natureza documentário | nature documentaire | Natur Doku | doğa belgeseli | وثائقي الطبيعة | प्रकृति डॉक्यूमेंट्री | 自然 ドキュメンタリー | 자연 다큐
    animals | hayvonot olami | wild animals | дикие животные | animales salvajes | animais selvagens | animaux sauvages | Wildtiere Doku | vahşi hayvanlar belgesel | الحيوانات البرية | जंगली जानवर | 野生動物 | 야생동물
    body | inson tanasi | human body explained | тело человека анатомия | cuerpo humano | corpo humano | corps humain | menschlicher Körper | insan vücudu | جسم الإنسان | मानव शरीर | 人体 仕組み | 인체의 신비
    physics | fizika | physics | физика | física | física explicada | physique | Physik | fizik | فيزياء | भौतिक विज्ञान | 物理学 | 물리학
    chemistry | kimyo | chemistry experiment | химия опыты | química experimentos | química experiências | chimie expérience | Chemie Experiment | kimya deney | كيمياء تجارب | रसायन विज्ञान | 化学 実験 | 화학 실험
    maths | matematika | mathematics | математика | matemáticas | matemática | mathématiques | Mathematik | matematik | رياضيات | गणित | 数学 | 수학
    tech | yangi texnologiyalar | new technology | новые технологии | nuevas tecnologías | novas tecnologias | nouvelles technologies | neue Technologie | yeni teknoloji | تكنولوجيا جديدة | नई तकनीक | 最新技術 | 신기술
    ai | sun'iy intellekt | artificial intelligence | искусственный интеллект | inteligencia artificial | inteligência artificial | intelligence artificielle | künstliche Intelligenz | yapay zeka | الذكاء الاصطناعي | आर्टिफिशियल इंटेलिजेंस | 人工知能 | 인공지능
    coding | dasturlash darslari | programming tutorial | программирование уроки | programación tutorial | programação curso | programmation tutoriel | Programmieren lernen | yazılım dersleri | تعلم البرمجة | प्रोग्रामिंग सीखें | プログラミング 入門 | 코딩 강의
    history | tarix | history documentary | история документальный | historia documental | história documentário | histoire documentaire | Geschichte Doku | tarih belgeseli | وثائقي تاريخي | इतिहास | 歴史 解説 | 역사 다큐
    tongues | ingliz tili darslari | learn a language | изучение языков | aprender idiomas | aprender idiomas rápido | apprendre une langue | Sprachen lernen | dil öğrenme | تعلم اللغات | भाषा सीखें | 語学 学習 | 외국어 공부
    how | qanday ishlaydi | how it works | как это устроено | cómo funciona | como funciona | comment ça marche | wie funktioniert das | nasıl çalışır | كيف يعمل | यह कैसे काम करता है | 仕組み 解説 | 작동 원리

    # sport
    sport | sport | sports highlights | спорт | deportes | esportes | sport moments forts | Sport Highlights | spor özet | رياضة | खेल हाइलाइट्स | スポーツ ハイライト | 스포츠 하이라이트
    football | futbol | football highlights | футбол обзор матча | fútbol resumen goles | futebol melhores momentos | football résumé buts | Fußball Highlights | futbol maç özeti | كرة القدم أهداف | फुटबॉल हाइलाइट्स | サッカー ハイライト | 축구 하이라이트
    fight | boks mma jang | boxing mma fight | бокс мма бой | boxeo mma pelea | boxe mma luta | boxe mma combat | Boxen MMA Kampf | boks mma dövüş | ملاكمة قتال | बॉक्सिंग एमएमए फाइट | 格闘技 ボクシング | 격투기 복싱
    wrestling | kurash | wrestling match freestyle | вольная борьба | lucha olímpica | luta olímpica | lutte libre combat | Ringen Kampf | güreş | مصارعة حرة | कुश्ती | レスリング 試合 | 레슬링 경기
    basketball | basketbol | basketball highlights | баскетбол | baloncesto | basquete | basket | Basketball | basketbol maç | كرة السلة | बास्केटबॉल | バスケットボール | 농구
    volleyball | voleybol | volleyball highlights | волейбол | voleibol | vôlei | volley-ball | Volleyball | voleybol maç | الكرة الطائرة | वॉलीबॉल | バレーボール | 배구
    tennis | tennis | tennis highlights | теннис | tenis | tênis | tennis match | Tennis Match | tenis maç | كرة المضرب تنس | टेनिस | テニス | 테니스
    motorsport | avtopoyga | formula 1 racing | формула 1 гонки | fórmula 1 carreras | fórmula 1 corrida | formule 1 course | Formel 1 Rennen | formula 1 yarış | فورمولا 1 سباق | फॉर्मूला 1 रेसिंग | F1 レース | F1 레이싱
    athletics | yengil atletika | athletics track and field | лёгкая атлетика | atletismo | atletismo prova | athlétisme | Leichtathletik | atletizm | ألعاب القوى | एथलेटिक्स | 陸上競技 | 육상 경기
    chess | shaxmat | chess | шахматы | ajedrez | xadrez | échecs | Schach | satranç | شطرنج | शतरंज | チェス | 체스
    workout | uyda mashq | home workout | тренировка дома | ejercicio en casa | treino em casa | entraînement à la maison | Training zu Hause | evde egzersiz | تمارين منزلية | घर पर एक्सरसाइज | 自宅 トレーニング | 홈트레이닝
    gym | sport zal mashqlari | gym training | тренажёрный зал | entrenamiento gimnasio | treino academia | musculation salle | Krafttraining Fitnessstudio | spor salonu antrenman | تمارين الجيم | जिम वर्कआउट | 筋トレ ジム | 헬스장 운동
    extreme | ekstremal sport | extreme sports | экстремальный спорт | deportes extremos | esportes radicais | sports extrêmes | Extremsport | ekstrem sporlar | رياضات خطرة | एक्सट्रीम स्पोर्ट्स | エクストリームスポーツ | 익스트림 스포츠

    # music
    music | musiqa | music | музыка | música | música brasileira | musique | Musik | müzik | موسيقى أغاني | संगीत गाने | 音楽 | 음악
    newsongs | yangi qo'shiqlar | new songs | новые песни | canciones nuevas | músicas novas | nouvelles chansons | neue Songs | yeni şarkılar | أغاني جديدة | नए गाने | 新曲 | 신곡
    hits | xit qo'shiqlar | top hits chart | хиты чарт | éxitos del momento | mais tocadas | tubes du moment | Charts Hits | hit şarkılar | أشهر الأغاني | हिट गाने | ヒット曲 ランキング | 인기 차트 음악
    clips | klip premyera | official music video | официальный клип премьера | videoclip oficial | clipe oficial | clip officiel | offizielles Musikvideo | resmi video klip | فيديو كليب حصري | ऑफिशियल म्यूजिक वीडियो | 公式 ミュージックビデオ | 뮤직비디오
    concerts | konsert | live concert | концерт | concierto en vivo | show ao vivo completo | concert live | Konzert live | canlı konser | حفلة كاملة | लाइव कॉन्सर्ट | ライブ コンサート | 콘서트 라이브
    pop | pop musiqa | pop music | поп музыка | música pop | pop nacional | musique pop | Popmusik | türkçe pop | بوب عربي | पॉप गाने | J-POP | K-POP
    rap | rep hip hop | rap hip hop | рэп хип хоп | rap español | rap nacional | rap français | Deutschrap | türkçe rap | راب عربي | हिंदी रैप | 日本語ラップ | 힙합 랩
    rock | rok musiqa | rock music | рок музыка | rock en español | rock nacional | rock français | Rockmusik | türkçe rock | روك عربي | रॉक म्यूजिक | 邦ロック | 록 음악
    electronic | elektron musiqa | electronic dance music | электронная музыка | música electrónica | música eletrônica | musique électronique | elektronische Musik | elektronik müzik | موسيقى إلكترونية | इलेक्ट्रॉनिक डांस म्यूजिक | EDM 音楽 | EDM 음악
    folk | milliy qo'shiqlar | folk music | народная музыка | música folclórica | música sertaneja raiz | musique traditionnelle | Volksmusik | türküler | موسيقى شعبية | लोक गीत | 民謡 | 국악 민요
    classical | mumtoz musiqa maqom | classical music | классическая музыка | música clásica | música clássica | musique classique | klassische Musik | klasik müzik | موسيقى كلاسيكية | शास्त्रीय संगीत | クラシック音楽 | 클래식 음악
    jazz | jaz musiqa | jazz music | джаз | jazz en vivo | jazz brasileiro | jazz français | Jazz Konzert | caz müzik | موسيقى الجاز | जैज़ संगीत | ジャズ | 재즈
    calm | sokin musiqa | relaxing music | спокойная музыка | música relajante | música relaxante | musique relaxante | Entspannungsmusik | dinlendirici müzik | موسيقى هادئة | शांत संगीत | 癒し 音楽 | 잔잔한 음악
    karaoke | karaoke | karaoke songs | караоке | karaoke en español | karaokê | karaoké | Karaoke deutsch | karaoke türkçe | كاريوكي | कराओके गाने | カラオケ | 노래방
    lessons | gitara darslari | guitar piano lesson | уроки гитары | clases de guitarra | aula de violão | cours de guitare | Gitarre lernen | gitar dersi | تعليم العزف | गिटार सीखें | ギター レッスン | 기타 강좌

    # film
    film | kino | movies | кино | cine películas | cinema filmes | cinéma films | Kino Filme | sinema film | أفلام سينما | फिल्म | 映画 | 영화
    trailers | kino treyler | official movie trailer | трейлер фильма | tráiler oficial | trailer oficial dublado | bande annonce | Trailer deutsch | film fragmanı | إعلان فيلم | फिल्म ट्रेलर | 映画 予告 | 영화 예고편
    reviews | kino sharhi | movie review | обзор фильма | crítica de película | crítica de filme | critique film | Filmkritik | film inceleme | مراجعة فيلم | मूवी रिव्यू | 映画 レビュー | 영화 리뷰
    shorts | qisqa metrajli film | short film | короткометражный фильм | cortometraje | curta metragem | court métrage | Kurzfilm | kısa film | فيلم قصير | शॉर्ट फिल्म | 短編映画 | 단편영화
    series | serial | tv series episode | сериал серия | serie capítulo | série episódio | série épisode | Serie Folge | dizi bölüm | مسلسل حلقة | सीरियल एपिसोड | ドラマ | 드라마
    cartoons | multfilm | cartoon for kids | мультфильм | dibujos animados | desenho animado | dessin animé | Zeichentrick für Kinder | çizgi film | رسوم متحركة | कार्टून | アニメーション 子供 | 어린이 만화
    anime | anime | anime | аниме | anime en español | anime dublado | animé vf | Anime deutsch | anime türkçe | أنمي | एनीमे | アニメ 新作 | 애니메이션
    comedy | kulgili videolar hajviya | stand up comedy | юмор стендап | comedia monólogo | comédia stand up | humour sketch | Comedy Kabarett | komedi skeç | كوميديا | कॉमेडी | お笑い | 코미디
    documentary | hujjatli film | full documentary | документальный фильм | documental completo | documentário completo | documentaire complet | Doku ganze Folge | belgesel | فيلم وثائقي | डॉक्यूमेंट्री | ドキュメンタリー | 다큐멘터리
    stars | aktyor intervyu | actor interview | интервью актёр | entrevista actor | entrevista ator | interview acteur | Interview Schauspieler | oyuncu röportaj | لقاء مع ممثل | अभिनेता इंटरव्यू | 俳優 インタビュー | 배우 인터뷰
    backstage | film sahna orti | making of film behind the scenes | как снимали фильм | detrás de cámaras película | bastidores do filme | making of film | Making of Film | kamera arkası film | كواليس فيلم | फिल्म मेकिंग | メイキング 映画 | 영화 메이킹
    theatre | teatr spektakl | theatre play | спектакль театр | obra de teatro | peça de teatro | pièce de théâtre | Theaterstück | tiyatro oyunu | مسرحية كاملة | नाटक रंगमंच | 舞台 演劇 | 연극 공연
    classics | eski o'zbek kino | classic movie | старое советское кино | cine clásico | filme clássico | film classique | Filmklassiker | yeşilçam filmi | أفلام قديمة | पुरानी फिल्म | 名作映画 | 고전 영화

    # games
    games | o'yinlar | gaming | игры | videojuegos | jogos | jeux vidéo | Gaming deutsch | oyun videoları | ألعاب فيديو | गेमिंग | ゲーム実況 | 게임
    newgames | yangi o'yinlar | new games trailer | новые игры | juegos nuevos | jogos novos lançamento | nouveaux jeux | neue Spiele | yeni oyunlar | ألعاب جديدة | नए गेम | 新作ゲーム | 신작 게임
    gamereviews | o'yin sharhi | game review | обзор игры | análisis de juego | análise de jogo | test jeu vidéo | Spieletest | oyun inceleme | مراجعة لعبة | गेम रिव्यू | ゲーム レビュー | 게임 리뷰
    walkthrough | o'yin o'tish | game walkthrough | прохождение игры | guía de juego completo | gameplay completo | let's play complet | Let's Play komplett | oyun bölüm oynanış | تختيم لعبة | गेमप्ले वॉकथ्रू | ゲーム 攻略 | 게임 공략
    esports | kibersport | esports highlights | киберспорт | esports torneo | esports campeonato | esport compétition | E-Sport Turnier | espor turnuva | رياضات إلكترونية | ईस्पोर्ट्स | eスポーツ 大会 | e스포츠 경기
    mobile | telefon uchun o'yinlar | mobile games | игры на телефон | juegos para móvil | jogos para celular | jeux mobiles | Handyspiele | mobil oyunlar | ألعاب الهاتف | मोबाइल गेम | スマホゲーム | 모바일 게임
    minecraft | minecraft o'zbekcha | minecraft | майнкрафт | minecraft español | minecraft português | minecraft français | minecraft deutsch | minecraft türkçe | ماين كرافت | माइनक्राफ्ट | マインクラフト | 마인크래프트
    shooters | otishma o'yin pubg | fps shooter gameplay | шутер геймплей | juego de disparos | jogo de tiro | jeu de tir fps | Shooter Gameplay | fps oyunu | ألعاب حرب شوتر | शूटिंग गेम | FPS ゲーム | FPS 게임
    racing | poyga o'yinlari | racing games | гоночные игры | juegos de carreras | jogos de corrida | jeux de course | Rennspiele | yarış oyunları | ألعاب سيارات | रेसिंग गेम | レースゲーム | 레이싱 게임
    strategy | strategiya o'yin | strategy games | стратегии игры | juegos de estrategia | jogos de estratégia | jeux de stratégie | Strategiespiele | strateji oyunları | ألعاب استراتيجية | स्ट्रेटेजी गेम | ストラテジーゲーム | 전략 게임
    indie | indi o'yinlar | indie games | инди игры | juegos indie | jogos indie | jeux indépendants | Indie Spiele | bağımsız oyunlar | ألعاب مستقلة | इंडी गेम | インディーゲーム | 인디 게임
    retro | eski o'yinlar | retro games | ретро игры | juegos retro | jogos antigos | jeux rétro | Retro Spiele | retro oyunlar | ألعاب قديمة | पुराने गेम | レトロゲーム | 고전 게임
    gamedev | o'yin yaratish | how to make a game | создание игр | crear videojuegos | criar jogos | créer un jeu vidéo | Spiele entwickeln | oyun yapımı | صناعة الألعاب | गेम डेवलपमेंट | ゲーム開発 | 게임 개발
    """

    /// Group, then its parts with their words in the order of `languages`.
    static let groups: [(id: String, parts: [(id: String, words: [String])])] = {
        var all: [(id: String, parts: [(id: String, words: [String])])] = []
        for line in table.split(separator: "\n") {
            let cells = line.split(separator: "|").map { String($0).trimmed }
            if line.hasPrefix("#") { all.append((line.dropFirst().description.trimmed, [])) }
            else if cells.count > 1, !all.isEmpty { all[all.count - 1].parts.append((cells[0], Array(cells.dropFirst()))) }
        }
        return all
    }()
}
