/// Constants representing the Algerian National Education & Higher Education (MESRS) System
/// Covering 69 Wilayas, Primary/Middle/Secondary Cycles, and Complete University Specialties & Modules.
class AlgerianEducationConstants {
  /// The 69 Algerian Wilayas (Law 26-06 of 4 April 2026 added 59-69)
  static const Map<int, String> wilayas = {
    1: '01 - أدرار (Adrar)',
    2: '02 - الشلف (Chlef)',
    3: '03 - الأغواط (Laghouat)',
    4: '04 - أم البواقي (Oum El Bouaghi)',
    5: '05 - باتنة (Batna)',
    6: '06 - بجاية (Béjaïa)',
    7: '07 - بسكرة (Biskra)',
    8: '08 - بشار (Béchar)',
    9: '09 - البليدة (Blida)',
    10: '10 - البويرة (Bouira)',
    11: '11 - تمنراست (Tamanrasset)',
    12: '12 - تبسة (Tébessa)',
    13: '13 - تلمسان (Tlemcen)',
    14: '14 - تيارت (Tiaret)',
    15: '15 - تيزي وزو (Tizi Ouzou)',
    16: '16 - الجزائر العاصمة (Alger)',
    17: '17 - الجلفة (Djelfa)',
    18: '18 - جيجل (Jijel)',
    19: '19 - سطيف (Sétif)',
    20: '20 - سعيدة (Saïda)',
    21: '21 - سكيكدة (Skikda)',
    22: '22 - سيدي بلعباس (Sidi Bel Abbès)',
    23: '23 - عنابة (Annaba)',
    24: '24 - قالمة (Guelma)',
    25: '25 - قسنطينة (Constantine)',
    26: '26 - المدية (Médéa)',
    27: '27 - مستغانم (Mostaganem)',
    28: '28 - المسيلة (M\'Sila)',
    29: '29 - معسكر (Mascara)',
    30: '30 - ورقلة (Ouargla)',
    31: '31 - وهران (Oran)',
    32: '32 - البيض (El Bayadh)',
    33: '33 - إليزي (Illizi)',
    34: '34 - برج بوعريريج (Bordj Bou Arréridj)',
    35: '35 - بومرداس (Boumerdès)',
    36: '36 - الطارف (El Tarf)',
    37: '37 - تندوف (Tindouf)',
    38: '38 - تسمسيلت (Tissemsilt)',
    39: '39 - الوادي (El Oued)',
    40: '40 - خنشلة (Khenchela)',
    41: '41 - سوق أهراس (Souk Ahras)',
    42: '42 - تيبازة (Tipaza)',
    43: '43 - ميلة (Mila)',
    44: '44 - عين الدفلى (Aïn Defla)',
    45: '45 - النعامة (Naâma)',
    46: '46 - عين تموشنت (Aïn Témouchent)',
    47: '47 - غرداية (Ghardaïa)',
    48: '48 - غليزان (Relizane)',
    49: '49 - تيميمون (Timimoun)',
    50: '50 - برج باجي مختار (Bordj Badji Mokhtar)',
    51: '51 - أولاد جلال (Ouled Djellal)',
    52: '52 - بني عباس (Béni Abbès)',
    53: '53 - عين صالح (In Salah)',
    54: '54 - عين قزام (In Guezzam)',
    55: '55 - تقرت (Touggourt)',
    56: '56 - جانت (Djanet)',
    57: '57 - المغير (El M\'Ghair)',
    58: '58 - المنيعة (El Meniaa)',
    59: '59 - آفلو (Aflou)',
    60: '60 - بريكة (Barika)',
    61: '61 - القنطرة (El Kantara)',
    62: '62 - بئر العاتر (Bir El Ater)',
    63: '63 - العريشة (El Aricha)',
    64: '64 - قصر الشلالة (Ksar Chellala)',
    65: '65 - عين وسارة (Aïn Oussera)',
    66: '66 - مسعد (Messaad)',
    67: '67 - قصر البخاري (Ksar El Boukhari)',
    68: '68 - بوسعادة (Bou Saâda)',
    69: '69 - الأبيض سيدي الشيخ (El Abiodh Sidi Cheikh)',
  };

  /// Full Academic Levels (All Algerian School & University Years)
  static const List<String> academicLevels = [
    '3AS BAC (السنة الثالثة ثانوي - بكالوريا)',
    '2AS (السنة الثانية ثانوي)',
    '1AS (السنة الأولى ثانوي)',
    '4AM BEM (السنة الرابعة متوسط - شهادة التعليم المتوسط)',
    '3AM (السنة الثالثة متوسط)',
    '2AM (السنة الثانية متوسط)',
    '1AM (السنة الأولى متوسط)',
    '5AP (السنة الخامسة ابتدائي)',
    '4AP (السنة الرابعة ابتدائي)',
    '3AP (السنة الثالثة ابتدائي)',
    '2AP (السنة الثانية ابتدائي)',
    '1AP (السنة الأولى ابتدائي)',
    'L1 (السنة الأولى ليسانس)',
    'L2 (السنة الثانية ليسانس)',
    'L3 (السنة الثالثة ليسانس)',
    'M1 (السنة الأولى ماستر)',
    'M2 (السنة الثانية ماستر)',
    'Ingéniorat / CP (مهندس دولة والأقسام التحضيرية)',
    'Sciences Médicales (الطب والصيدلة وطب الأسنان)',
    'Doctorat / Résidanat (دكتوراه وما بعد التدرج)',
  ];

  /// Concise Arabic cohort year labels paired with registration year codes
  static const Map<String, String> yearCodeToCohortLabel = {
    '1AP': 'أولى ابتدائي (1AP)',
    '2AP': 'ثانية ابتدائي (2AP)',
    '3AP': 'ثالثة ابتدائي (3AP)',
    '4AP': 'رابعة ابتدائي (4AP)',
    '5AP': 'خامسة ابتدائي (5AP)',
    '1AM': 'أولى متوسط (1AM)',
    '2AM': 'ثانية متوسط (2AM)',
    '3AM': 'ثالثة متوسط (3AM)',
    '4AM (BEM)': 'رابعة متوسط (BEM)',
    '1AS': 'أولى ثانوي (1AS)',
    '2AS': 'ثانية ثانوي (2AS)',
    '3AS (BAC)': 'ثالثة ثانوي (BAC)',
    'L1': 'أولى جامعي ليسانس (L1)',
    'L2': 'ثانية جامعي ليسانس (L2)',
    'L3': 'ثالثة جامعي ليسانس (L3)',
    'M1': 'ماستر 1 جامعي (M1)',
    'M2': 'ماستر 2 جامعي وتخرج (M2)',
    'Master / Engineer': 'ماستر / هندسة (Master)',
    'Ingéniorat / CP': 'مهندس دولة والأقسام التحضيرية (Ingéniorat)',
    'Sciences Médicales': 'العلوم الطبية والبيطرية (Médecine)',
    'Doctorat / Résidanat': 'دكتوراه وما بعد التدرج (Doctorat)',
    // Alternate labels from TeacherProfileEditorModal
    '5th Year Primary (5AP)': 'خامسة ابتدائي (5AP)',
    '4th Middle School (BEM)': 'رابعة متوسط (BEM)',
    '1st Year Secondary (1AS)': 'أولى ثانوي (1AS)',
    '2nd Year Secondary (2AS)': 'ثانية ثانوي (2AS)',
    '3rd Year Secondary (BAC)': 'ثالثة ثانوي (BAC)',
    'License & University (L1-L3)': 'أولى جامعي ليسانس (L1)',
    'Master & Engineering (M1-M2 / Ing)': 'ماستر 1 جامعي (M1)',
    'Medical Sciences (1ère-7ème Année)': 'العلوم الطبية والبيطرية (Médecine)',
  };

  /// All cohort level options (in clean Arabic order)
  static const List<String> allCohortYearLabels = [
    'ثالثة ثانوي (BAC)',
    'ثانية ثانوي (2AS)',
    'أولى ثانوي (1AS)',
    'رابعة متوسط (BEM)',
    'ثالثة متوسط (3AM)',
    'ثانية متوسط (2AM)',
    'أولى متوسط (1AM)',
    'خامسة ابتدائي (5AP)',
    'رابعة ابتدائي (4AP)',
    'ثالثة ابتدائي (3AP)',
    'ثانية ابتدائي (2AP)',
    'أولى ابتدائي (1AP)',
    'أولى جامعي ليسانس (L1)',
    'ثانية جامعي ليسانس (L2)',
    'ثالثة جامعي ليسانس (L3)',
    'ماستر 1 جامعي (M1)',
    'ماستر 2 جامعي وتخرج (M2)',
    'مهندس دولة والأقسام التحضيرية (Ingéniorat)',
    'العلوم الطبية والبيطرية (Médecine)',
    'دكتوراه وما بعد التدرج (Doctorat)',
  ];

  /// Secondary Education Academic Streams (شعب البكالوريا)
  static const List<String> secondaryStreams = [
    'علوم تجريبية (Sciences Expérimentales)',
    'رياضيات (Mathématiques)',
    'تقني رياضي (Technique Mathématique)',
    'تسيير واقتصاد (Gestion et Économie)',
    'آداب وفلسفة (Lettres et Philosophie)',
    'لغات أجنبية (Langues Étrangères)',
  ];

  /// Complete Algerian Higher Education Specialties -> All Real Taught Modules (MESRS)
  static const Map<String, List<String>> universitySpecialtyModules = {
    // 1. الرياضيات والإعلام الآلي (MI)
    'جذع مشترك رياضيات وإعلام آلي (MI)': [
      'التحليل الرياضي 1 و 2 (Analyse 1 & 2)',
      'الجبر الخطي 1 و 2 (Algèbre 1 & 2)',
      'الخوارزميات وهياكل المعطيات (ASD 1 & 2)',
      'بنية الآلة 1 و 2 (Structure Machine)',
      'الاحتمالات والإحصاء (Probabilités & Statistique)',
      'المنطق الرياضي والجبر المنطقي (Logique Mathématique)',
      'الأدوات المكتبية والبرمجة الأولية (Outils de Programmation)',
      'تقنيات التعبير والاتصال (TCE / Terminologie)',
    ],
    'الإعلام الآلي وهندسة البرمجيات (Informatique / SI)': [
      'الخوارزميات المتقدمة وتعقيد الحساب (Algorithmique Avancée)',
      'قواعد البيانات العلائقية وSQL (Bases de Données / BDD)',
      'هندسة البرمجيات والتصميم (Génie Logiciel / UML)',
      'أنظمة التشغيل لينكس/ويندوز (Systèmes d\'Exploitation / OS)',
      'معمارية الحواسيب والأسيمبلي (Architecture des Ordinateurs)',
      'البرمجة كائنية التوجه (POO Java / C++ / Dart)',
      'نظرية اللغات والمترجمات (Théorie des Langages & Compilation)',
      'هندسة أنظمة المعلومات (Systèmes d\'Information / SI)',
      'تطوير تطبيقات الويب والموبايل (Développement Web & Mobile)',
      'الواجهات والتفاعل إنسان-آلة (IHM)',
    ],
    'الذكاء الاصطناعي وعلم البيانات (IA & Data Science)': [
      'التعلم الآلي والتعلم العميق (Machine & Deep Learning)',
      'استخراج البيانات والبيانات الضخمة (Data Mining & Big Data)',
      'رؤية الحاسوب ومعالجة الصور (Computer Vision)',
      'معالجة اللغات الطبيعية (NLP & LLMs)',
      'تمثيل المعرفة والاستدلال (Représentation des Connaissances)',
      'التحسين الرياضي والخوارزميات الوراثية (Optimisation)',
      'برمجة بايثون لعلم البيانات (Python Data Science)',
      'الاحتمالات المتقدمة والإحصاء الاستدلالي (Statistiques)',
      'الأنظمة متعددة الوكلاء والروبوتيك (SMA & Robotique)',
    ],
    'الشبكات والأمن السيبراني (Réseaux & Cybersécurité)': [
      'شبكات الحاسوب وبروتوكولات TCP/IP (Réseaux)',
      'التشفير وأمن البيانات (Cryptographie)',
      'أمن الشبكات والأنظمة (Sécurité des Réseaux & Firewalls)',
      'الأنظمة الموزعة والحوسبة السحابية (Systèmes Distribués & Cloud)',
      'إدارة خوادم لينكس والشبكات (Administration Systèmes)',
      'اختبار الاختراق والتحليل الجنائي الرقمي (Pentest & Forensics)',
      'الشبكات اللاسلكية وإنترنت الأشياء (Réseaux Sans Fil & IoT)',
      'المصادقة وبروتوكولات الأمان (Protocoles de Sécurité)',
    ],
    'الرياضيات التطبيقية والبحثية (Mathématiques)': [
      'التحليل الرياضي 3 و 4 (Analyse 3 & 4)',
      'التحليل المركب والدوال الهولومورفية (Analyse Complexe)',
      'الطوبولوجيا والمساحات المترية (Topologie)',
      'التحليل الدالي ونظرية المؤثرات (Analyse Fonctionnelle)',
      'المعادلات التفاضلية والجزئية (EDO & EDP)',
      'التحليل العددي والمحاكاة (Analyse Numérique)',
      'حساب التفاضل ونظرية القياس (Théorie de la Mesure)',
      'بحوث العمليات والبرمجة الخطية (Recherche Opérationnelle)',
      'العمليات التصادفية وسلاسل ماركوف (Processus Stochastiques)',
    ],

    // 2. العلوم والتكنولوجيا والهندسة والمدارس العليا (ST & Ingéniorat)
    'جذع مشترك علوم وتكنولوجيا (ST)': [
      'الرياضيات 1 و 2: التحليل والجبر (Analyse & Algèbre ST)',
      'الفيزياء 1: الميكانيك النقطية (Mécanique du Point)',
      'الفيزياء 2: الكهرباء والمغناطيسية (Électricité & Magnétisme)',
      'الكيمياء 1: بنية المادة (Structure de la Matière)',
      'الكيمياء 2: الديناميكا الحرارية والكيميائية (Thermodynamique)',
      'الإعلام الآلي والبرمجة (Informatique Pascal / C / Python)',
      'الاحتمالات والإحصاء والطرق العددية (Méthodes Numériques)',
      'الرسم التقني والتكنولوجي (Dessin Technique)',
      'الاهتزازات والأمواج الميكانيكية (Vibrations & Ondes)',
    ],
    'الهندسة المدنية والأشغال العمومية (Génie Civil)': [
      'مقاومة المواد (RDM - Résistance des Matériaux)',
      'ميكانيك الإنشاءات وحساب الهياكل (Calcul des Structures / FEM)',
      'الخرسانة المسلحة والسابقة الإجهاد (Béton Armé BAEL / Eurocode)',
      'الهياكل المعدنية والمعدنية الخفيفة (Charpente Métallique)',
      'ميكانيك التربة والجيوتقنية والأساسات (Mécanique des Sols)',
      'ميكانيك الموائع والهيدروليك الحضري (Mécanique des Fluides)',
      'مواد البناء والطرق والجسور والأنفاق (Matériaux & VRD)',
      'الهندسة الزلزالية وقانون RPA الجزائري (Génie Parasismique)',
      'الطبوغرافيا وتسيير المشاريع (Topographie & BIM)',
    ],
    'الهندسة الميكانيكية والطيران (Génie Mécanique)': [
      'الميكانيك التحليلية وميكانيك الجسم الصلب (Mécanique Rationnelle)',
      'مقاومة المواد ونظرية المرونة (RDM & Élasticité)',
      'ميكانيك الموائع والديناميكا الهوائية (Mécanique des Fluides)',
      'الديناميكا الحرارية والآلات الحرارية (Thermodynamique Appliquée)',
      'انتقال الحرارة والكتلة (Transfert Thermique)',
      'التصميم الميكانيكي والرسم بالحاسوب (CAO / SolidWorks / CATIA)',
      'طرق التصنيع والتشغيل الآلي (Fabrication Mécanique / CNC)',
      'علم المعادن والمواد المركبة (Métallurgie & Matériaux)',
      'الاهتزازات والصيانة الصناعية (Vibrations & Maintenance)',
    ],
    'الهندسة الكهربائية والإلكتروتقني (Électrotechnique)': [
      'الدوائر الكهربائية والشبكات ثلاثية الطور (Circuits Électriques)',
      'الآلات الكهربائية والمحولات (Machines Électriques)',
      'إلكترونيك القوى والاستطاعة (Électronique de Puissance)',
      'شبكات نقل وتوزيع الطاقة الكهربائية (Réseaux Électriques)',
      'الحماية الكهربائية والمحطات (Protection des Réseaux)',
      'التحكم في المحركات الكهربائية (Commande des Machines)',
      'الكهرومغناطيسية والأمواج الموجهة (Électromagnétisme)',
      'القياسات الكهربائية والأجهزة (Mesures Électriques)',
      'الطاقات المتجددة والشمسية وطاقة الرياح (Énergies Renouvelables)',
    ],
    'الإلكترونيك والاتصالات والآلية (Électronique & Auto)': [
      'الإلكترونيك التماثلي والمضخمات (Électronique Analogique)',
      'الإلكترونيك الرقمي والمنطق التوافقي (Électronique Numérique)',
      'الأنظمة الخطية والتحكم الآلي PID (Automatique & Régulation)',
      'معالجة الإشارة الرقمية والتحويلات (Traitement du Signal)',
      'المعالجات الدقيقة والمتحكمات FPGA/ARM (Microprocesseurs)',
      'الاتصالات السلكية واللاسلكية والألياف (Télécommunications)',
      'الهوائيات وانتشار الأمواج (Antennes & Hyperfréquences)',
      'الروبوتيك الصناعي والميكاترونيك (Robotique Industrielle)',
      'الأتمتة الصناعية المتحكمات PLC (Automates Programmables)',
    ],
    'هندسة الطرائق والبتروكيماويات (Génie des Procédés)': [
      'الديناميكا الحرارية للطور والتوازن (Thermodynamique Chimique)',
      'ظواهر الانتقال: كمية الحركة والحرارة والكتلة (Phénomènes de Transfert)',
      'العمليات الوحدوية: التقطير والامتصاص (Opérations Unitaires)',
      'حركية التفاعلات وهندسة المفاعلات (Cinétique & Réacteurs)',
      'ميكانيك الموائع الصناعية والمضخات (Mécanique des Fluides)',
      'تكرير البترول والغاز والبتروكيماويات (Raffinage & Pétrochimie)',
      'هندسة البيئة ومعالجة المياه الصناعية (Génie Environnemental)',
      'محاكاة الطرائق والتحكم فيها (Simulation Aspen / HYSYS)',
    ],
    'الهندسة المعمارية والعمران (Architecture & Urbanisme)': [
      'ورشة التصميم المعماري (Atelier de Projet Architectural)',
      'تاريخ ونظريات العمارة الإسلامية والعالمية (Histoire Architecture)',
      'التهيئة العمرانية وتخطيط المدن (Urbanisme & PDAU/POS)',
      'تكنولوجيا البناء والهياكل المعمارية (Technologie de Construction)',
      'الهندسة الوصفية والرسم المعماري (Géométrie Descriptive)',
      'العمارة البيومناخية والمستدامة (Architecture Bioclimatique)',
      'أدوات التصميم الرقمي (AutoCAD / Revit BIM / 3ds Max)',
      'ترميم المعالم والتراث المعماري (Patrimoine & Restauration)',
    ],
    'الأقسام التحضيرية والمدارس العليا (CPST / ESI / ENP)': [
      'التحليل الرياضي المعمق CP1 & CP2 (Analyse Approfondie)',
      'الجبر العام والخطي المعمق CP1 & CP2 (Algèbre Approfondie)',
      'الفيزياء المعمقة: ميكانيك، كهرومغناطيسية، بصريات (Physique CP)',
      'الكيمياء العامة والعضوية للمدارس العليا (Chimie CP)',
      'الخوارزميات وهياكل المعطيات المتقدمة (ALGO / SFSD ESI)',
      'معمارية الأنظمة ونظم التشغيل (SYST / ARCHI ESI)',
      'الميكانيك العقلانية والترموديناميك الهندسي (Mécanique Rationnelle)',
      'التحضير لمسابقة الالتحاق بالمدارس العليا (Concours Grandes Écoles)',
    ],

    // 3. العلوم الطبية والبيطرية وشبه الطبي
    'الطب البشري (Médecine Générale)': [
      'التشريح البشري والعضوي والعصبي (Anatomie)',
      'علم وظائف الأعضاء البشرية (Physiologie)',
      'الكيمياء الحيوية الطبية والسريرية (Biochimie Médicale)',
      'علم الأنسجة وعلم الأجنة (Histologie & Embryologie)',
      'البيوفيزياء والوراثة الطبية (Biophysique & Génétique)',
      'علم السيميولوجيا والفحص السريري (Sémiologie Médicale)',
      'علم الأدوية وعلم التشريح المرضي (Pharmacologie & Anapath)',
      'الميكروبيولوجيا والطفيليات الطبية (Microbiologie & Parasitologie)',
      'علم المناعة والأمراض المعدية (Immunologie & Infectiologie)',
      'الأمراض الباطنية والجراحة العامة (Pathologie Médico-Chirurgicale)',
      'طب الأطفال وطب النساء والتوليد (Pédiatrie & Gynéco-Obstétrique)',
      'التحضير لمسابقة الإقامة الطبية (Concours Résidanat)',
    ],
    'الصيدلة (Pharmacie)': [
      'الكيمياء التحليلية والتحليل الآلي (Chimie Analytique)',
      'الكيمياء العضوية والمعدنية الصيدلانية (Chimie Organique & Minérale)',
      'الكيمياء الصيدلانية العلاجية (Chimie Thérapeutique)',
      'علم الأدوية السريري والحركية الدوائية (Pharmacologie)',
      'الصيدلانيات والتكنولوجيا الصيدلانية (Pharmacie Galénique)',
      'علم السموم والرقابة الدوائية (Toxicologie)',
      'علم العقاقير والنباتات الطبية (Pharmacognosie & Botanique)',
      'الميكروبيولوجيا الصيدلانية والبيوكيمياء (Microbiologie & Biochimie)',
      'الهيماتولوجيا والمناعة السريرية (Hématologie & Immunologie)',
    ],
    'طب وجراحة الأسنان (Médecine Dentaire)': [
      'تشريح الأسنان والرأس والعنق (Anatomie Dentaire)',
      'طب الأسنان المحافظ وعلاج الجذور (OCE / Endodontie)',
      'التعويضات السنية الثابتة والمتحركة (Prothèse Conjointe & Adjointe)',
      'تقويم الأسنان والفكين (ODF - Orthopédie Dento-Faciale)',
      'أمراض اللثة والأنسجة الداعمة (Parodontologie)',
      'جراحة الفم وأمراض الفم (Pathologie & Chirurgie Buccale)',
      'طب أسنان الأطفال والوقاية (Pédodontie)',
      'المواد الحيوية السنية والأشعة (Biomatériaux & Radiologie)',
    ],
    'الطب البيطري (Médecine Vétérinaire)': [
      'التشريح المقارن للحيوانات (Anatomie Vétérinaire)',
      'الفيزيولوجيا والبيوكيمياء الحيوانية (Physiologie Animale)',
      'علم الطفيليات والأمراض الطفيلية (Parasitologie Vétérinaire)',
      'علم الأحياء الدقيقة والأمراض المعدية (Microbiologie & Infectieux)',
      'الجراحة والتخدير البيطري (Chirurgie Vétérinaire)',
      'تغذية الحيوان والإنتاج الحيواني (Zootechnie & Nutrition)',
      'أمراض الأبقار والمجترات والدواجن (Pathologie Ruminants & Aviaire)',
      'التكاثر والتوليد البيطري (Reproduction Animale)',
    ],
    'الشبه طبي والتمريض والقبالة (Paramédical)': [
      'التشريح وعلم وظائف الأعضاء (Anatomie-Physiologie)',
      'تقنيات التمريض والعناية السريرية (Soins Infirmiers)',
      'علم الأدوية التطبيقي والجرعات (Pharmacologie Appliquée)',
      'الميكروبيولوجيا والوقاية من العدوى (Hygiène Hospitalière)',
      'رعاية الأم والطفل والقبالة (Gynéco-Obstétrique & Puériculture)',
      'الإسعافات الأولية والإنعاش الطبي (Urgences & Réanimation)',
      'التصوير الطبي والأشعة والمخبر (Imagerie & Laboratoire Médical)',
    ],

    // 4. علوم المادة (SM - Sciences de la Matière)
    'جذع مشترك علوم المادة (SM)': [
      'التحليل الرياضي 1 و 2 (Analyse 1 & 2 SM)',
      'الجبر الخطي 1 و 2 (Algèbre 1 & 2 SM)',
      'الفيزياء 1: الميكانيك النقطية (Mécanique du Point)',
      'الفيزياء 2: الكهرباء والمغناطيسية (Électricité & Magnétisme)',
      'الكيمياء 1: البنية الذرية والروابط (Structure de la Matière)',
      'الكيمياء 2: الديناميكا الحرارية والكيميائية (Thermodynamique)',
      'الإعلام الآلي وبرمجة C/Python (Informatique SM)',
      'منهجية البحث العلمي والمخبرية (Méthodologie & TP)',
    ],
    'الفيزياء الأساسية والطاقوية (Physique)': [
      'ميكانيك الكم 1 و 2 (Mécanique Quantique)',
      'الكهرومغناطيسية والأمواج (Électromagnétisme)',
      'الفيزياء الإحصائية والديناميكا الحرارية (Physique Statistique)',
      'البصريات الهندسية والموجية والليزر (Optique & Lasers)',
      'الميكانيك التحليلية ولاغرانج (Mécanique Analytique)',
      'فيزياء الحالة الصلبة وأشباه الموصلات (Physique du Solide)',
      'الفيزياء النووية والإشعاعية (Physique Nucléaire)',
      'الطرق الرياضية للفيزياء (Physique Mathématique)',
    ],
    'الكيمياء الأساسية والتحليلية والعضوية (Chimie)': [
      'الكيمياء العضوية وآليات التفاعلات (Chimie Organique)',
      'الكيمياء التحليلية والمعايرة (Chimie Analytique)',
      'التحليل الطيفي IR / RMN / UV / MS (Spectroscopie)',
      'الكيمياء الفيزيائية والحركية (Chimie Physique & Cinétique)',
      'الكيمياء المعدنية والتنسيقية (Chimie Inorganique)',
      'الكيمياء الكهربائية (Électrochimie)',
      'كيمياء البوليمرات والمواد (Chimie des Polymères)',
      'الكيمياء الكمية والنمذجة الجزيئية (Chimie Quantique)',
    ],

    // 5. علوم الطبيعة والحياة والأرض والزراعة (SNV & STU)
    'جذع مشترك علوم الطبيعة والحياة (SNV)': [
      'بيولوجيا الخلية والبيولوجيا الجزيئية (Biologie Cellulaire)',
      'الكيمياء العامة والعضوية والحيوية (Chimie & Biochimie)',
      'الرياضيات والإحصاء الحيوي (Mathématiques & Biostatistique)',
      'بيولوجيا الحيوان والنبات (Biologie Animale & Végétale)',
      'الجيولوجيا العامة وعلم البيئة (Géologie & Écologie)',
      'الفيزياء الحيوية (Biophysique SNV)',
      'علم الوراثة الأساسي (Génétique SNV)',
      'أدوات الإعلام الآلي الحيوي (Bureautique & Bioinfo)',
    ],
    'البيولوجيا والفيزيولوجيا والوراثة (Biologie)': [
      'البيولوجيا الجزيئية والتعبير الجيني (Biologie Moléculaire)',
      'علم الوراثة المندلي والجزيئي (Génétique)',
      'فيزيولوجيا الحيوان الكبرى (Physiologie des Grandes Fonctions)',
      'فيزيولوجيا النبات والهرمونات (Physiologie Végétale)',
      'علم الأنسجة والأجنة المقارن (Histologie & Embryologie)',
      'علم المناعة الخلوية والخلطية (Immunologie)',
      'البيوإعلامية وتحليل التسلسلات (Bioinformatique)',
    ],
    'البيوكيمياء والميكروبيولوجيا والبيوتكنولوجيا (Biochimie & Micro)': [
      'الكيمياء الحيوية الأيضية والإنزيمية (Biochimie Métabolique)',
      'علم الأحياء الدقيقة العام والتطبيقي (Microbiologie)',
      'الفيروسات والفطريات الطبية (Virologie & Mycologie)',
      'البيوتكنولوجيا الحيوية والهندسة الوراثية (Biotechnologie)',
      'طرق التحليل الكيميائي الحيوي والكروماتوغرافيا (Techniques d\'Analyse)',
      'مراقبة الجودة الميكروبيولوجية (Contrôle Qualité)',
    ],
    'العلوم الفلاحية والبيئة والتغذية (Agronomie & Alimentaire)': [
      'علم التربة والخصوبة والتسميد (Pédologie & Fertilisation)',
      'إنتاج المحاصيل ووقاية النباتات (Phytotechnie & Protection)',
      'علوم الأغذية وتكنولوجيا التصنيع الغذائي (Agroalimentaire)',
      'التغذية السريرية والحمية الغذائية (Nutrition Humaine)',
      'علم البيئة وحماية النظم البيئية (Écologie & Environnement)',
      'الاقتصاد الفلاحي والتنمية الريفية (Économie Rurale)',
    ],
    'علوم الأرض والكون والجيولوجيا (STU / Géologie)': [
      'الجيولوجيا البنيوية والتكتونية (Géologie Structurale)',
      'علم الصخور والمعادن (Pétrologie & Minéralogie)',
      'الهيدروجيولوجيا والموارد المائية (Hydrogéologie)',
      'الجيولوجيا البترولية والمنجمية (Géologie Pétrolière & Minière)',
      'الجيوفيزياء والجيوتقنية (Géophysique & Géotechnique)',
      'نظم المعلومات الجغرافية والاستشعار (SIG & Télédétection)',
      'الجغرافيا الطبيعية وتهيئة الإقليم (Aménagement du Territoire)',
    ],

    // 6. العلوم الاقتصادية والتجارية والتسيير (SECG)
    'جذع مشترك علوم اقتصادية وتجارية وتسيير (SECG)': [
      'الاقتصاد الجزئي 1 و 2 (Microéconomie 1 & 2)',
      'الاقتصاد الكلي 1 و 2 (Macroéconomie 1 & 2)',
      'المحاسبة المالية 1 و 2 وفق SCF (Comptabilité Générale)',
      'الرياضيات 1 و 2 والإحصاء الوصفي والاستدلالي (Maths & Statistique)',
      'مدخل لعلم الاقتصاد وتاريخ الوقائع (Introduction à l\'Économie)',
      'مدخل لإدارة الأعمال والتسيير (Management Général)',
      'المدخل للقانون والقانون التجاري (Introduction au Droit)',
    ],
    'المالية والمحاسبة والنظام المالي (SCF / Comptabilité)': [
      'المحاسبة المالية المعمقة وفق SCF (Comptabilité Approfondie)',
      'محاسبة الشركات والمجمعات (Comptabilité des Sociétés)',
      'التحليل المالي وتشخيص المؤسسة (Analyse Financière)',
      'محاسبة التسيير والمحاسبة التحليلية (Comptabilité Analytique)',
      'الجباية العمومية وضرائب المؤسسة الجزائرية (Fiscalité)',
      'التدقيق المحاسبي والمالي ومراقبة الحسابات (Audit Financier)',
      'الرياضيات المالية وتقييم الأصول (Mathématiques Financières)',
      'المعايير الدولية للمحاسبة IAS/IFRS',
    ],
    'العلوم الاقتصادية والنقدية والقياسية (Économie)': [
      'الاقتصاد النقدي والمصرفي والبنوك (Économie Monétaire & Bancaire)',
      'الاقتصاد القياسي والنمذجة (Économétrie & EViews/Stata)',
      'الاقتصاد الدولي والتجارة الخارجية (Économie Internationale)',
      'المالية العامة وسياسات الميزانية (Finances Publiques)',
      'النمو الاقتصادي والتنمية المستدامة (Développement Économique)',
      'البحوث العملياتية والبرمجة الاقتصادية (Recherche Opérationnelle)',
      'أسواق رأس المال والبورصة (Marchés Financiers)',
    ],
    'علوم التسيير والمناجمنت والموارد البشرية (Management)': [
      'التسيير الاستراتيجي للمؤسسة (Management Stratégique)',
      'إدارة الموارد البشرية والمهارات (GRH)',
      'مراقبة التسيير ولوحات القيادة (Contrôle de Gestion)',
      'إدارة المشاريع والتنظيم المؤسسي (Gestion de Projets)',
      'المقاولاتية وإنشاء المؤسسات الناشئة (Entrepreneuriat)',
      'الإدارة اللوجستية وسلاسل الإمداد (Supply Chain / Logistique)',
      'إدارة الجودة الشاملة ISO (Management Qualité)',
    ],
    'العلوم التجارية والتسويق (Marketing & Commerce)': [
      'التسويق الاستراتيجي والعملي (Marketing Stratégique & Opérationnel)',
      'سلوك المستهلك وبحوث التسويق (Comportement du Consommateur)',
      'التسويق الرقمي والتجارة الإلكترونية (E-Marketing & E-Commerce)',
      'التجارة الدولية وتقنيات الاستيراد والتصدير (Commerce International)',
      'الاتصال التجاري وتقنيات التفاوض (Négociation Commerciale)',
      'تسيير العلامة التجارية والمبيعات (Brand & Sales Management)',
    ],

    // 7. الحقوق والعلوم السياسية (Droit & Sciences Po)
    'الحقوق - القانون الخاص والعام (Droit)': [
      'المدخل للعلوم القانونية: نظرية القانون والحق (Introduction au Droit)',
      'القانون المدني: الالتزامات والعقود والمسؤولية (Droit Civil)',
      'القانون الدستوري والنظم السياسية المقارنة (Droit Constitutionnel)',
      'القانون الإداري والمنازعات الإدارية (Droit Administratif)',
      'القانون التجاري والشركات والإفلاس (Droit Commercial)',
      'القانون الجنائي العام والخاص (Droit Pénal)',
      'قانون الإجراءات الجزائية (Procédure Pénale)',
      'قانون الإجراءات المدنية والإدارية (CPCA)',
      'قانون الأسرة والمواريث (Droit de la Famille)',
      'قانون العمل والضمان الاجتماعي (Droit du Travail)',
      'القانون الدولي العام والخاص وحقوق الإنسان (Droit International)',
      'منهجية البحث القانوني والتعليق على القرارات (Méthodologie Juridique)',
    ],
    'العلوم السياسية والعلاقات الدولية (Sciences Politiques)': [
      'مدخل للعلوم السياسية وتاريخ الأفكار (Sciences Politiques)',
      'العلاقات الدولية والجيوبوليتيك (Relations Internationales)',
      'النظم السياسية المقارنة والحوكمة (Systèmes Politiques)',
      'السياسات العامة والإدارة العمومية (Politiques Publiques)',
      'المنظمات الدولية والإقليمية (Organisations Internationales)',
      'الدبلوماسية وحل النزاعات الدولية (Diplomatie)',
      'منهجية البحث في العلوم السياسية (Méthodologie)',
    ],

    // 8. الآداب واللغات الأجنبية والترجمة
    'اللغة والأدب العربي (Lettres Arabes)': [
      'النحو والصرف والإعراب التطبيقي',
      'البلاغة العربية وعلم العروض والموسيقى الشعرية',
      'فقه اللغة وعلم الدلالة والمعجمية',
      'الأدب العربي القديم (الجاهلي، الأموي، العباسي)',
      'الأدب العربي الحديث والمعاصر والأدب الجزائري',
      'النقد الأدبي القديم والحديث والمناهج النقدية',
      'اللسانيات العامة والعربية وتحليل الخطاب',
      'الأدب المقارن ومنهجية البحث الأدبي',
    ],
    'اللغة الفرنسية وآدابها (Langue Française)': [
      'اللسانيات الفرنسية والتداولية (Linguistique & Pragmatique)',
      'علم الصرف والتركيب الفرنسي (Morphosyntaxe & Grammaire)',
      'الصوتيات والفونولوجيا (Phonétique & Phonologie)',
      'الأدب الفرنسي والفرنكوفوني الجزائري (Littérature)',
      'فهم وتعبير كتابي وشفهي (CE / PE / CO / PO)',
      'تعليمية اللغة الفرنسية (Didactique du FLE)',
      'تقنيات البحث الأكاديمي والمنهجية (Méthodologie Universitaire)',
    ],
    'اللغة الإنجليزية وآدابها (Langue Anglaise)': [
      'اللسانيات العامة والتطبيقية (General & Applied Linguistics)',
      'القواعد الأكاديمية والتركيب (Academic Grammar & Syntax)',
      'الصوتيات الإنجليزية والنطق (Phonetics & Phonology)',
      'الأدب الإنجليزي والأمريكي والمقارن (Literature)',
      'الحضارة البريطانية والأمريكية (Civilization)',
      'التعبير الكتابي الأكاديمي (Academic Writing & Essay)',
      'تعليمية الإنجليزية كلغة أجنبية (TEFL / Didactics)',
      'منهجية البحث العلمي (Research Methodology)',
    ],
    'الترجمة التحريرية والفورية (Traduction)': [
      'الترجمة العامة: عربي - فرنسي - إنجليزي (Traduction Générale)',
      'الترجمة المتخصصة القانونية والاقتصادية والعلمية (Traduction Spécialisée)',
      'الترجمة الفورية والتتبعية (Interprétation Consécutive & Simultanée)',
      'علم المصطلح والتوثيق (Terminologie & Lexicologie)',
      'نظريات الترجمة واللسانيات التقابلية (Traductologie)',
      'الترجمة بمساعدة الحاسوب (TAO / CAT Tools)',
    ],
    'اللغات الأجنبية: إسبانية / ألمانية / إيطالية / أمازيغية': [
      'القواعد والتركيب اللغوي الأساسي والمتقدم (Grammaire)',
      'المحادثة والاستماع والصوتيات (Oral & Phonétique)',
      'الترجمة من وإلى اللغة التخصصية (Traduction)',
      'الأدب والحضارة والثقافة (Littérature & Civilisation)',
      'اللسانيات التطبيقية وتعليمية اللغة (Linguistique & Didactique)',
      'اللغة واللسانيات الأمازيغية وآدابها (Tamazight)',
    ],

    // 9. العلوم الإنسانية والاجتماعية والإسلامية والرياضية والتربوية
    'علم النفس وعلوم التربية والأرطوفونيا (Psychologie)': [
      'مدخل إلى علم النفس ومدارسه (Psychologie Générale)',
      'علم النفس العيادي والمرضي (Psychologie Clinique & Pathologique)',
      'علم النفس التربوي والمدرسي (Psychologie Éducative)',
      'علم نفس النمو للطفل والمراهق (Psychologie du Développement)',
      'الأرطوفونيا وعلاج اضطرابات النطق واللغة (Orthophonie)',
      'القياس النفسي والاختبارات العقلية (Psychométrie)',
      'علم النفس العمل والتنظيم (Psychologie du Travail)',
      'صعوبات التعلم والتكفل النفسي (Troubles d\'Apprentissage)',
    ],
    'علم الاجتماع والديموغرافيا والفلسفة (Sociologie & Philo)': [
      'مدخل إلى علم الاجتماع والنظريات السوسيولوجية (Sociologie)',
      'منهجية البحث الاجتماعي والإحصاء (Méthodologie & Enquête)',
      'علم الاجتماع الحضري والتربوي والتنظيم (Sociologie Spécialisée)',
      'الديموغرافيا والسكان والتنمية (Démographie)',
      'الفلسفة اليونانية والإسلامية والحديثة والمعاصرة (Philosophie)',
      'المنطق الصوري والرمزي ونظرية المعرفة (Logique & Épistémologie)',
    ],
    'علوم الإعلام والاتصال والتاريخ (Journalisme & Histoire)': [
      'مدخل لعلوم الإعلام والاتصال والصحافة (Sciences de l\'Information)',
      'الصحافة المكتوبة والسمعية البصرية والرقمية (Journalisme)',
      'نظريات الاتصال والرأي العام (Théories de la Communication)',
      'التاريخ القديم والوسيط والإسلامي (Histoire Ancienne & Islamique)',
      'التاريخ المعاصر وتاريخ الثورة التحريرية الجزائرية (Histoire Contemporaine)',
      'علم الآثار والمخطوطات والوثائق (Archéologie)',
    ],
    'العلوم الإسلامية والشريعة (Sciences Islamiques)': [
      'أصول الفقه والقواعد الفقهية والمقاصد',
      'الفقه المقارن وفقه المعاملات المالية المعاصرة',
      'التفسير وعلوم القرآن والقراءات',
      'الحديث النبوي وعلومه ومصطلح الحديث',
      'العقيدة الإسلامية ومقارنة الأديان',
      'الدعوة والثقافة الإسلامية والسيرة النبوية',
      'الأحوال الشخصية والمواريث الشرعية',
    ],
    'علوم وتقنيات النشاطات البدنية والرياضية (STAPS)': [
      'التشريح والفيزيولوجيا للجهد الرياضي (Anatomie & Physiologie du Sport)',
      'علم التدريب الرياضي والتحضير البدني (Théorie de l\'Entraînement)',
      'الميكانيك الحيوية الحركية (Biomécanique)',
      'علم النفس الرياضي والتربية الحركية (Psychologie du Sport)',
      'الإدارة والتسيير الرياضي (Management du Sport)',
      'ديداكتيك الأنشطة الرياضية الجماعية والفردية (Didactique EPS)',
    ],
    'المدارس العليا للأساتذة (ENS)': [
      'علم النفس التربوي والتنموي (Psychopédagogie)',
      'الديداكتيك العامة وديداكتيك التخصص (Didactique)',
      'التشريع المدرسي والأخلاقيات المهنية (Législation Scolaire)',
      'طرق التدريس والتقويم التربوي (Évaluation Pédagogique)',
      'تكنولوجيا الإعلام والاتصال في التعليم (TICE)',
      'مقاييس التخصص العلمي أو الأدبي للمدرسة العليا (Spécialité ENS)',
    ],
  };

  /// All recognized Algerian university specialties list
  static List<String> get universitySpecialties =>
      universitySpecialtyModules.keys.toList(growable: false);

  /// Full bilingual Academic Subjects list
  static const List<String> subjects = [
    'الرياضيات (Mathématiques)',
    'العلوم الفيزيائية (Physique-Chimie)',
    'علوم الطبيعة والحياة (Sciences de la Nature et de la Vie)',
    'اللغة العربية وآدابها (Langue Arabe)',
    'التاريخ والجغرافيا - الاجتماعيات (Histoire-Géographie)',
    'العلوم الإسلامية / التربية الإسلامية (Sciences Islamiques)',
    'الفلسفة (Philosophie)',
    'اللغة الفرنسية (Français)',
    'اللغة الإنجليزية (Anglais)',
    'الإعلام الآلي / المعلوماتية (Informatique)',
    'التربية المدنية (Éducation Civique)',
    'التربية العلمية والتكنولوجية (Sciences & Technologie)',
    'الاقتصاد والمناجمنت (Économie & Management)',
    'القانون (Droit)',
    'التسيير المحاسبي والمالي (Comptabilité & Finance)',
    'الهندسة المدنية (Génie Civil)',
    'الهندسة الميكانيكية (Génie Mécanique)',
    'الهندسة الكهربائية (Génie Électrique)',
    'هندسة الطرائق (Génie des Procédés)',
    'اللغة الأمازيغية (Tamazight)',
    'اللغة الإسبانية / الألمانية / الإيطالية (3ème Langue)',
  ];

  /// Complete Arabic subject names used in Pre-University Cohort Creation & Teacher Profiles
  static const List<String> arabicSubjects = [
    'الرياضيات',
    'الفيزياء والكيمياء',
    'العلوم الطبيعية',
    'اللغة العربية',
    'التاريخ والجغرافيا (الاجتماعيات)',
    'العلوم الإسلامية / التربية الإسلامية',
    'الفلسفة',
    'اللغة الفرنسية',
    'اللغة الإنجليزية',
    'الإعلام الآلي',
    'التربية المدنية',
    'التربية العلمية والتكنولوجية',
    'التسيير المحاسبي والمالي',
    'الاقتصاد والمناجمنت',
    'القانون',
    'الهندسة المدنية',
    'الهندسة الميكانيكية',
    'الهندسة الكهربائية',
    'هندسة الطرائق',
    'اللغة الأمازيغية',
    'اللغة الإسبانية / الألمانية / الإيطالية',
  ];

  /// Returns true if a given year/level label belongs to University & Higher Education.
  static bool isUniversityYearLabel(String yearLabel) {
    final lower = yearLabel.toLowerCase();
    return lower.contains('ليسانس') ||
        lower.contains('ماستر') ||
        lower.contains('جامعي') ||
        lower.contains('مهندس') ||
        lower.contains('طبية') ||
        lower.contains('دكتوراه') ||
        lower.contains('l1') ||
        lower.contains('l2') ||
        lower.contains('l3') ||
        lower.contains('m1') ||
        lower.contains('m2') ||
        lower.contains('master') ||
        lower.contains('ingéniorat') ||
        lower.contains('médecine') ||
        lower.contains('doctorat') ||
        lower.contains('university');
  }

  /// Flattened deduplicated list of core university modules (for quick tags & profile suggestions).
  static List<String> get allUniversityModules {
    final seen = <String>{};
    final result = <String>[];
    for (final modules in universitySpecialtyModules.values) {
      for (final m in modules) {
        if (seen.add(m)) {
          result.add(m);
        }
      }
    }
    return result;
  }

  /// Maps teacher's selected registration/profile years to canonical cohort dropdown labels.
  /// Returns ONLY matching years if [teachingYears] is non-empty.
  static List<String> resolveTeacherCohortYears(List<String> teachingYears) {
    if (teachingYears.isEmpty) {
      return List<String>.from(allCohortYearLabels);
    }

    final resolved = <String>[];
    for (final raw in teachingYears) {
      final cleaned = raw.trim();
      if (cleaned.isEmpty) continue;

      if (yearCodeToCohortLabel.containsKey(cleaned)) {
        final label = yearCodeToCohortLabel[cleaned]!;
        if (!resolved.contains(label)) resolved.add(label);
        continue;
      }

      // Partial code match (e.g. "3AS", "BEM", "4AM", "L1", "M1", "ثالثة ثانوي")
      final matched = allCohortYearLabels.where((lbl) =>
          lbl.toLowerCase().contains(cleaned.toLowerCase()) ||
          cleaned.toLowerCase().contains(lbl.split('(').first.trim().toLowerCase()));
      if (matched.isNotEmpty) {
        for (final m in matched) {
          if (!resolved.contains(m)) resolved.add(m);
        }
      } else if (!resolved.contains(cleaned)) {
        resolved.add(cleaned);
      }
    }

    return resolved.isEmpty ? List<String>.from(allCohortYearLabels) : resolved;
  }

  /// Resolves streams or University Specialties appropriate for a selected cohort year/level.
  static List<String> streamsForYearLabel(String yearLabel) {
    final lower = yearLabel.toLowerCase();
    if (lower.contains('ابتدائي') || lower.contains('ap')) {
      return const ['تعليم ابتدائي عام'];
    }
    if (lower.contains('متوسط') || lower.contains('am') || lower.contains('bem')) {
      return const ['تعليم متوسط عام'];
    }
    if (lower.contains('أولى ثانوي') || lower.contains('1as')) {
      return const [
        'جذع مشترك علوم وتكنولوجيا',
        'جذع مشترك آداب',
      ];
    }
    if (isUniversityYearLabel(yearLabel)) {
      if (lower.contains('طبية') || lower.contains('médecine')) {
        return universitySpecialties
            .where((s) =>
                s.contains('الطب') ||
                s.contains('الصيدلة') ||
                s.contains('الأسنان') ||
                s.contains('الشبه طبي'))
            .toList(growable: false);
      }
      if (lower.contains('مهندس') || lower.contains('ingéniorat')) {
        return universitySpecialties
            .where((s) =>
                s.contains('الهندسة') ||
                s.contains('الإلكترونيك') ||
                s.contains('الطرائق') ||
                s.contains('الأقسام التحضيرية') ||
                s.contains('الإعلام الآلي') ||
                s.contains('الذكاء الاصطناعي') ||
                s.contains('الشبكات') ||
                s.contains('علوم وتكنولوجيا'))
            .toList(growable: false);
      }
      return universitySpecialties;
    }
    return const [
      'علوم تجريبية',
      'رياضيات',
      'تقني رياضي',
      'تسيير واقتصاد',
      'آداب وفلسفة',
      'لغات أجنبية',
    ];
  }

  /// Returns modules/subjects tailored to BOTH academic level AND selected stream/university specialty.
  static List<String> subjectsForLevelAndStream(String yearLabel, {String? stream}) {
    if (isUniversityYearLabel(yearLabel)) {
      final cleanStream = (stream ?? '').trim();
      if (cleanStream.isNotEmpty) {
        if (universitySpecialtyModules.containsKey(cleanStream)) {
          return List<String>.from(universitySpecialtyModules[cleanStream]!);
        }
        final lowerStream = cleanStream.toLowerCase();
        for (final entry in universitySpecialtyModules.entries) {
          final keyLower = entry.key.toLowerCase();
          if (keyLower.contains(lowerStream) || lowerStream.contains(keyLower.split('(').first.trim())) {
            return List<String>.from(entry.value);
          }
        }
      }
      // Fallback: first university specialty modules or flattened core university modules
      final streams = streamsForYearLabel(yearLabel);
      if (streams.isNotEmpty && universitySpecialtyModules.containsKey(streams.first)) {
        return List<String>.from(universitySpecialtyModules[streams.first]!);
      }
      return allUniversityModules.take(20).toList(growable: false);
    }

    return subjectsForYearLabel(yearLabel);
  }

  /// Returns complete Arabic subjects tailored for a selected Algerian academic year.
  static List<String> subjectsForYearLabel(String yearLabel) {
    final lower = yearLabel.toLowerCase();
    if (lower.contains('ابتدائي') || lower.contains('ap')) {
      return const [
        'الرياضيات',
        'اللغة العربية',
        'اللغة الفرنسية',
        'اللغة الإنجليزية',
        'التربية العلمية والتكنولوجية',
        'التربية الإسلامية',
        'التاريخ والجغرافيا (الاجتماعيات)',
        'التربية المدنية',
        'اللغة الأمازيغية',
      ];
    }
    if (lower.contains('متوسط') || lower.contains('am') || lower.contains('bem')) {
      return const [
        'الرياضيات',
        'الفيزياء والكيمياء',
        'العلوم الطبيعية',
        'اللغة العربية',
        'التاريخ والجغرافيا (الاجتماعيات)',
        'التربية الإسلامية',
        'التربية المدنية',
        'اللغة الفرنسية',
        'اللغة الإنجليزية',
        'الإعلام الآلي',
        'اللغة الأمازيغية',
      ];
    }
    if (isUniversityYearLabel(yearLabel)) {
      return subjectsForLevelAndStream(yearLabel);
    }
    return List<String>.from(arabicSubjects);
  }

  static String getWilayaName(int? code) {
    if (code == null) return 'غير محدد';
    return wilayas[code] ?? 'ولاية $code';
  }
}
