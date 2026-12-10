<?php

namespace App\Services;

class BilingualTaxonomyService
{
    /**
     * Complete Algerian 69 Wilayas mapping (Code => [Arabic, French]).
     */
    public const WILAYAS = [
        1 => ['Adrar', 'أدرار'],
        2 => ['Chlef', 'الشلف'],
        3 => ['Laghouat', 'الأغواط'],
        4 => ['Oum El Bouaghi', 'أم البواقي'],
        5 => ['Batna', 'باتنة'],
        6 => ['Béjaïa', 'بجاية'],
        7 => ['Biskra', 'بسكرة'],
        8 => ['Béchar', 'بشار'],
        9 => ['Blida', 'البليدة'],
        10 => ['Bouira', 'البويرة'],
        11 => ['Tamanrasset', 'تمنراست'],
        12 => ['Tébessa', 'تبسة'],
        13 => ['Tlemcen', 'تلمسان'],
        14 => ['Tiaret', 'تيارت'],
        15 => ['Tizi Ouzou', 'تيزي وزو'],
        16 => ['Alger', 'الجزائر العاصمة'],
        17 => ['Djelfa', 'الجلفة'],
        18 => ['Jijel', 'جيجل'],
        19 => ['Sétif', 'سطيف'],
        20 => ['Saïda', 'سعيدة'],
        21 => ['Skikda', 'سكيكدة'],
        22 => ['Sidi Bel Abbès', 'سيدي بلعباس'],
        23 => ['Annaba', 'عنابة'],
        24 => ['Guelma', 'قالمة'],
        25 => ['Constantine', 'قسنطينة'],
        26 => ['Médéa', 'المدية'],
        27 => ['Mostaganem', 'مستغانم'],
        28 => ['M\'Sila', 'المسيلة'],
        29 => ['Mascara', 'معسكر'],
        30 => ['Ouargla', 'ورقلة'],
        31 => ['Oran', 'وهران'],
        32 => ['El Bayadh', 'البيض'],
        33 => ['Illizi', 'إليزي'],
        34 => ['Bordj Bou Arréridj', 'برج بوعريريج'],
        35 => ['Boumerdès', 'بومرداس'],
        36 => ['El Tarf', 'الطارف'],
        37 => ['Tindouf', 'تندوف'],
        38 => ['Tissemsilt', 'تيسمسيلت'],
        39 => ['El Oued', 'الوادي'],
        40 => ['Khenchela', 'خنشلة'],
        41 => ['Souk Ahras', 'سوق أهراس'],
        42 => ['Tipaza', 'تيبازة'],
        43 => ['Mila', 'ميلة'],
        44 => ['Aïn Defla', 'عين الدفلى'],
        45 => ['Naâma', 'النعامة'],
        46 => ['Aïn Témouchent', 'عين تموشنت'],
        47 => ['Ghardaïa', 'غرداية'],
        48 => ['Relizane', 'غليزان'],
        49 => ['Timimoun', 'تيميمون'],
        50 => ['Bordj Badji Mokhtar', 'برج باجي مختار'],
        51 => ['Ouled Djellal', 'أولاد جلال'],
        52 => ['Béni Abbès', 'بني عباس'],
        53 => ['In Salah', 'عين صالح'],
        54 => ['In Guezzam', 'عين قزام'],
        55 => ['Touggourt', 'تقرت'],
        56 => ['Djanet', 'جانت'],
        57 => ['El M\'Ghair', 'المغير'],
        58 => ['El Meniaa', 'المنيعة'],
        // Law 26-06 of 4 April 2026 (JO n° 25 of 5 April 2026): 11 new wilayas.
        59 => ['Aflou', 'آفلو'],
        60 => ['Barika', 'بريكة'],
        61 => ['El Kantara', 'القنطرة'],
        62 => ['Bir El Ater', 'بئر العاتر'],
        63 => ['El Aricha', 'العريشة'],
        64 => ['Ksar Chellala', 'قصر الشلالة'],
        65 => ['Aïn Ouessara', 'عين وسارة'],
        66 => ['Messaad', 'مسعد'],
        67 => ['Ksar El Boukhari', 'قصر البخاري'],
        68 => ['Bou Saâda', 'بوسعادة'],
        69 => ['El Abiodh Sidi Cheikh', 'الأبيض سيدي الشيخ'],
    ];

    /**
     * Academic Subjects Bilingual Synonyms.
     */
    public const SUBJECTS = [
        'mathematics' => ['الرياضيات', 'Mathématiques', 'Maths', 'رياضيات'],
        'physics' => ['العلوم الفيزيائية', 'Physique-Chimie', 'Physique', 'فيزياء'],
        'natural_sciences' => ['علوم الطبيعة والحياة', 'Sciences de la Vie et de la Terre', 'Sciences', 'علوم'],
        'arabic_literature' => ['اللغة العربية وآدابها', 'Langue Arabe', 'عربية', 'أدب عربي'],
        'french' => ['اللغة الفرنسية', 'Français', 'فرنسية'],
        'english' => ['اللغة الإنجليزية', 'Anglais', 'إنجليزية'],
        'philosophy' => ['الفلسفة', 'Philosophie', 'فلسفة'],
        'history_geography' => ['التاريخ والجغرافيا', 'Histoire-Géographie', 'اجتماعيات', 'تاريخ وجغرافيا'],
        'islamic_sciences' => ['العلوم الإسلامية', 'Sciences Islamiques', 'تربية إسلامية', 'علوم إسلامية'],
        'computer_science' => ['الإعلام الآلي', 'Informatique', 'معلوماتية'],
        'economics_management' => ['الاقتصاد والمناجمنت', 'Économie et Gestion', 'تسيير واقتصاد'],
        'civil_engineering' => ['الهندسة المدنية', 'Génie Civil', 'مدنية'],
        'mechanical_engineering' => ['الهندسة الميكانيكية', 'Génie Mécanique', 'ميكانيك'],
        'electrical_engineering' => ['الهندسة الكهربائية', 'Génie Électrique', 'كهرباء'],
        // University Domains & Specialties Bilingual Synonyms
        'univ_mi' => ['رياضيات وإعلام آلي', 'MI', 'Mathématiques et Informatique', 'إعلام آلي', 'معلوماتية', 'Informatique'],
        'univ_ai_data' => ['الذكاء الاصطناعي', 'Intelligence Artificielle', 'IA', 'Data Science', 'علم البيانات', 'Machine Learning', 'التعلم الآلي'],
        'univ_networks_sec' => ['الشبكات', 'Réseaux', 'الأمن السيبراني', 'Cybersécurité', 'Sécurité Informatique', 'Systèmes Distribués'],
        'univ_algorithms' => ['الخوارزميات', 'Algorithmique', 'ASD', 'Structures de Données', 'هياكل المعطيات', 'البرمجة', 'Programmation'],
        'univ_databases' => ['قواعد البيانات', 'Bases de Données', 'BDD', 'SQL', 'Systèmes d\'Information', 'أنظمة المعلومات', 'SI'],
        'univ_os_arch' => ['أنظمة التشغيل', 'Systèmes d\'Exploitation', 'OS', 'بنية الآلة', 'Structure Machine', 'Architecture des Ordinateurs', 'Compilation', 'المترجمات'],
        'univ_analysis_algebra' => ['التحليل الرياضي', 'Analyse', 'الجبر الخطي', 'Algèbre', 'الاحتمالات والإحصاء', 'Probabilités', 'Statistiques', 'الطوبولوجيا', 'Topologie'],
        'univ_st' => ['علوم وتكنولوجيا', 'ST', 'Sciences et Technologie', 'Ingéniorat', 'مهندس دولة', 'الأقسام التحضيرية', 'CPST'],
        'univ_rdm_fluid' => ['مقاومة المواد', 'RDM', 'Résistance des Matériaux', 'ميكانيك الموائع', 'Mécanique des Fluides', 'الخرسانة المسلحة', 'Béton Armé', 'الجيوتقنية', 'Géotechnique'],
        'univ_thermo_proc' => ['الديناميكا الحرارية', 'Thermodynamique', 'انتقال الحرارة', 'Transfert Thermique', 'هندسة الطرائق', 'Génie des Procédés', 'بتروكيماويات', 'Pétrochimie'],
        'univ_elec_auto' => ['الإلكترونيك', 'Électronique', 'الآلية والتحكم', 'Automatique', 'معالجة الإشارة', 'Traitement du Signal', 'الإلكتروتقني', 'Électrotechnique', 'الاتصالات', 'Télécommunications'],
        'univ_architecture' => ['الهندسة المعمارية', 'Architecture', 'العمران', 'Urbanisme', 'التصميم المعماري', 'Atelier d\'Architecture', 'تاريخ العمارة'],
        'univ_medicine' => ['الطب البشري', 'Médecine', 'التشريح', 'Anatomie', 'علم وظائف الأعضاء', 'Physiologie', 'الأنسجة', 'Histologie', 'الجنين', 'Embryologie', 'الباطنية', 'Sémiologie'],
        'univ_pharmacy' => ['الصيدلة', 'Pharmacie', 'علم الأدوية', 'Pharmacologie', 'الصيدلانيات', 'Pharmacie Galénique', 'علم السموم', 'Toxicologie', 'Pharmacognosie'],
        'univ_dental' => ['طب الأسنان', 'Médecine Dentaire', 'ODF', 'تعويضات الأسنان', 'Prothèse Dentaire', 'تشريح الأسنان', 'Anatomie Dentaire'],
        'univ_vet_paramed' => ['البيطرة', 'Vétérinaire', 'الشبه طبي', 'Paramédical', 'التمريض', 'Soins Infirmiers'],
        'univ_sm' => ['علوم المادة', 'SM', 'Sciences de la Matière', 'ميكانيك الكم', 'Mécanique Quantique', 'الكهرومغناطيسية', 'Électromagnétisme', 'الكيمياء العضوية', 'Chimie Organique', 'التحليل الطيفي', 'Spectroscopie'],
        'univ_snv_bio' => ['علوم الطبيعة والحياة', 'SNV', 'البيولوجيا', 'Biologie', 'البيوكيمياء', 'Biochimie', 'الميكروبيولوجيا', 'Microbiologie', 'الوراثة', 'Génétique', 'الفلاحة', 'Agronomie'],
        'univ_stu_geo' => ['علوم الأرض', 'STU', 'الجيولوجيا', 'Géologie', 'علم المعادن', 'Minéralogie', 'تخطيط وإقليم', 'Aménagement'],
        'univ_secg_fin' => ['العلوم الاقتصادية', 'SECG', 'Économie', 'المحاسبة', 'Comptabilité', 'SCF', 'التحليل المالي', 'Analyse Financière', 'الاقتصاد الجزئي', 'Microéconomie', 'Macroéconomie', 'التسويق', 'Marketing'],
        'univ_law_pol' => ['الحقوق', 'Droit', 'القانون المدني', 'Droit Civil', 'القانون الدستوري', 'Droit Constitutionnel', 'القانون الإداري', 'Droit Administratif', 'القانون الجنائي', 'العلوم السياسية', 'Sciences Politiques'],
        'univ_langs_lit' => ['الآداب واللغات', 'Lettres', 'اللسانيات', 'Linguistique', 'الترجمة', 'Traduction', 'الأدب المقارن', 'Littérature', 'الصوتيات', 'Phonétique'],
        'univ_shs_islamic' => ['العلوم الإنسانية', 'SHS', 'علم النفس', 'Psychologie', 'علم الاجتماع', 'Sociologie', 'الأرطوفونيا', 'Orthophonie', 'الإعلام والاتصال', 'العلوم الإسلامية', 'الشريعة', 'STAPS', 'ENS'],
    ];

    /**
     * Algerian Higher Education (MESRS) University Specialties -> Modules Catalog.
     */
    public const UNIVERSITY_SPECIALTIES = [
        [
            'domain' => 'الرياضيات والإعلام الآلي (MI)',
            'specialty' => 'جذع مشترك رياضيات وإعلام آلي (MI)',
            'modules' => [
                'التحليل الرياضي 1 و 2 (Analyse 1 & 2)',
                'الجبر الخطي 1 و 2 (Algèbre 1 & 2)',
                'الخوارزميات وهياكل المعطيات (ASD)',
                'بنية الآلة 1 و 2 (Structure Machine)',
                'الاحتمالات والإحصاء (Probabilités & Statistique)',
                'المنطق الرياضي (Logique Mathématique)',
                'تقنيات التعبير والاتصال (TCE)',
                'الأدوات المكتبية والمعلوماتية (Outils de Programmation)',
            ],
        ],
        [
            'domain' => 'الرياضيات والإعلام الآلي (MI)',
            'specialty' => 'الإعلام الآلي وهندسة البرمجيات (Informatique)',
            'modules' => [
                'هندسة البرمجيات (Génie Logiciel / UML)',
                'قواعد البيانات المتقدمة (Bases de Données / SQL)',
                'أنظمة التشغيل (Systèmes d\'Exploitation)',
                'معمارية الحواسيب (Architecture des Ordinateurs)',
                'نظرية اللغات والمترجمات (Compilation)',
                'تطوير الويب والتطبيقات (Développement Web & Mobile)',
                'البرمجة كائنية التوجه (POO Java/C++)',
                'هندسة نظم المعلومات (Systèmes d\'Information)',
            ],
        ],
        [
            'domain' => 'الرياضيات والإعلام الآلي (MI)',
            'specialty' => 'الذكاء الاصطناعي وعلم البيانات (IA & Data)',
            'modules' => [
                'التعلم الآلي والتعلم العميق (Machine & Deep Learning)',
                'استخراج البيانات والبيانات الضخمة (Data Mining & Big Data)',
                'تمثيل المعرفة والمنطق (Représentation des Connaissances)',
                'معالجة اللغات الطبيعية (NLP)',
                'رؤية الحاسوب ومعالجة الصور (Vision par Ordinateur)',
                'التحسين والأمثلة (Optimisation & Métaheuristiques)',
                'برمجة بايثون لعلم البيانات (Python Data Science)',
                'الاحتمالات المتقدمة والاستدلال (Statistique Inférentielle)',
            ],
        ],
        [
            'domain' => 'الرياضيات والإعلام الآلي (MI)',
            'specialty' => 'الشبكات والأمن السيبراني (Réseaux & Sécurité)',
            'modules' => [
                'شبكات الحاسوب وبروتوكولات TCP/IP (Réseaux)',
                'التشفير وأمن المعلومات (Cryptographie)',
                'أمن الشبكات والأنظمة (Sécurité des Réseaux)',
                'الأنظمة الموزعة والحوسبة السحابية (Cloud & Distribué)',
                'إدارة أنظمة لينكس والخوادم (Administration Systèmes)',
                'اختبار الاختراق والتحليل الجنائي الرقمي (Pentest & Forensics)',
                'الشبكات اللاسلكية وإنترنت الأشياء (IoT)',
            ],
        ],
        [
            'domain' => 'الرياضيات والإعلام الآلي (MI)',
            'specialty' => 'الرياضيات التطبيقية والبحثية (Mathématiques)',
            'modules' => [
                'التحليل الرياضي 3 و 4 (Analyse 3 & 4)',
                'التحليل المركب والدوال (Analyse Complexe)',
                'الطوبولوجيا والمساحات المترية (Topologie)',
                'التحليل العددي (Analyse Numérique)',
                'المعادلات التفاضلية والجزئية (EDO & EDP)',
                'بحوث العمليات والبرمجة الخطية (Recherche Opérationnelle)',
                'حساب التفاضل والقياس (Théorie de la Mesure)',
                'العمليات التصادفية (Processus Stochastiques)',
            ],
        ],
        [
            'domain' => 'العلوم والتكنولوجيا والهندسة (ST)',
            'specialty' => 'جذع مشترك علوم وتكنولوجيا (ST)',
            'modules' => [
                'الرياضيات 1 و 2 (Analyse & Algèbre ST)',
                'الفيزياء 1: الميكانيك النقطية (Mécanique du Point)',
                'الفيزياء 2: الكهرباء والمغناطيسية (Électricité & Magnétisme)',
                'الكيمياء 1 و 2: بنية المادة والديناميكا (Chimie 1 & 2)',
                'الإعلام الآلي وبرمجة فورتران/C (Informatique 1 & 2)',
                'الرسم التقني والتكنولوجي (Dessin Technique)',
                'منهجية البحث والتحرير التقني (Méthodologie)',
            ],
        ],
        [
            'domain' => 'العلوم والتكنولوجيا والهندسة (ST)',
            'specialty' => 'الهندسة المدنية والأشغال العمومية (Génie Civil)',
            'modules' => [
                'مقاومة المواد (RDM - Résistance des Matériaux)',
                'الخرسانة المسلحة والسابقة الإجهاد (Béton Armé & BAEL)',
                'ميكانيك التربة والجيوتقنية (Mécanique des Sols)',
                'ميكانيك الإنشاءات والهياكل (Calcul des Structures / FEM)',
                'الهياكل المعدنية والمنشآت الفنية (Charpente Métallique)',
                'ميكانيك الموائع والهيدروليك (Mécanique des Fluides)',
                'مواد البناء والطرق والجسور (Matériaux & Routes)',
                'الهندسة الزلزالية (Génie Parasismique RPA)',
            ],
        ],
        [
            'domain' => 'العلوم والتكنولوجيا والهندسة (ST)',
            'specialty' => 'الهندسة الميكانيكية (Génie Mécanique)',
            'modules' => [
                'الميكانيك التحليلية وميكانيك الجسم الصلب (Mécanique Rationnelle)',
                'مقاومة المواد والمرونة (RDM & Élasticité)',
                'الديناميكا الحرارية التطبيقية (Thermodynamique Appliquée)',
                'ميكانيك الموائع (Mécanique des Fluides)',
                'التصميم الميكانيكي والرسم بالحاسوب (CAO / SolidWorks)',
                'انتقال الحرارة والآلات الحرارية (Transfert Thermique)',
                'علم المعادن والمواد (Métallurgie & Matériaux)',
                'التحكم والاهتزازات الميكانيكية (Vibrations)',
            ],
        ],
        [
            'domain' => 'العلوم والتكنولوجيا والهندسة (ST)',
            'specialty' => 'الهندسة الكهربائية والإلكتروتقني (Électrotechnique)',
            'modules' => [
                'تحليل الدوائر الكهربائية (Circuits Électriques)',
                'الآلات الكهربائية والمحولات (Machines Électriques)',
                'إلكترونيك القوى والاستطاعة (Électronique de Puissance)',
                'شبكات نقل وتوزيع الطاقة الكهربائية (Réseaux Électriques)',
                'الكهرومغناطيسية التطبيقية (Électromagnétisme)',
                'التحكم في المحركات والآليات (Commande des Machines)',
                'القياسات الكهربائية والحماية (Mesures & Protection)',
                'الطاقات المتجددة والشمسية (Énergies Renouvelables)',
            ],
        ],
        [
            'domain' => 'العلوم والتكنولوجيا والهندسة (ST)',
            'specialty' => 'الإلكترونيك والاتصالات والآلية (Électronique)',
            'modules' => [
                'الإلكترونيك التماثلي والرقمي (Électronique Analogique & Numérique)',
                'الأنظمة الخطية والتحكم الآلي (Automatique & Asservissement)',
                'معالجة الإشارة الرقمية (Traitement du Signal)',
                'المعالجات الدقيقة والمتحكمات (Microprocesseurs & Arduino/FPGA)',
                'نظم الاتصالات والهوائيات (Télécommunications)',
                'الروبوتيك والذكاء الصناعي (Robotique Industrielle)',
                'الإلكترونيات الصناعية والأجهزة (Instrumentation)',
            ],
        ],
        [
            'domain' => 'العلوم والتكنولوجيا والهندسة (ST)',
            'specialty' => 'هندسة الطرائق والبتروكيماويات (Génie des Procédés)',
            'modules' => [
                'العمليات الوحدوية والتفاعلات (Opérations Unitaires)',
                'الديناميكا الحرارية الكيميائية (Thermodynamique Chimique)',
                'حركية التفاعلات والمفاعلات (Cinétique & Réacteurs)',
                'ظواهر الانتقال والكتلة والحرارة (Phénomènes de Transfert)',
                'ميكانيك الموائع الصناعية (Mécanique des Fluides)',
                'تكرير البترول والبتروكيماويات (Raffinage & Pétrochimie)',
                'هندسة البيئة ومعالجة المياه (Traitement des Eaux)',
            ],
        ],
        [
            'domain' => 'العلوم والتكنولوجيا والهندسة (ST)',
            'specialty' => 'الهندسة المعمارية والعمران (Architecture)',
            'modules' => [
                'ورشة التصميم المعماري (Atelier de Projet Architectural)',
                'تاريخ ونظريات العمارة (Histoire de l\'Architecture)',
                'التهيئة العمرانية وتخطيط المدن (Urbanisme)',
                'تكنولوجيا البناء والمواد (Technologie de Construction)',
                'الهندسة الوصفية والمنظور (Géométrie Descriptive)',
                'العمارة المناخية والمستدامة (Architecture Bioclimatique)',
                'الرسم المعماري الرقمي (AutoCAD / Revit / BIM)',
            ],
        ],
        [
            'domain' => 'العلوم الطبية والبيطرية (Sciences Médicales)',
            'specialty' => 'الطب البشري (Médecine)',
            'modules' => [
                'التشريح البشري العام والعضوي (Anatomie)',
                'علم وظائف الأعضاء (Physiologie Humaine)',
                'الكيمياء الحيوية الطبية (Biochimie Médicale)',
                'علم الأنسجة والأجنة (Histologie & Embryologie)',
                'البيوفيزياء الطبية (Biophysique)',
                'علم السيميولوجيا والفحص السريري (Sémiologie)',
                'علم الأدوية وعلم الأمراض (Pharmacologie & Anatomopathologie)',
                'الميكروبيولوجيا والطفيليات (Microbiologie & Parasitologie)',
                'طب الباطنة والجراحة والأطفال والنساء (Pathologies & Clinique)',
            ],
        ],
        [
            'domain' => 'العلوم الطبية والبيطرية (Sciences Médicales)',
            'specialty' => 'الصيدلة (Pharmacie)',
            'modules' => [
                'الكيمياء التحليلية والمعدنية (Chimie Analytique & Minérale)',
                'الكيمياء العضوية والصيدلانية (Chimie Organique & Thérapeutique)',
                'علم الأدوية والصيدلانيات (Pharmacologie & Galénique)',
                'علم السموم والبيوكيمياء (Toxicologie & Biochimie)',
                'علم العقاقير والنباتات الطبية (Pharmacognosie & Botanique)',
                'الميكروبيولوجيا الطبية والصناعية (Microbiologie)',
                'التشريح والفيزيولوجيا (Anatomie & Physiologie)',
            ],
        ],
        [
            'domain' => 'العلوم الطبية والبيطرية (Sciences Médicales)',
            'specialty' => 'طب وجراحة الأسنان (Médecine Dentaire)',
            'modules' => [
                'تشريح الأسنان والرأس والعنق (Anatomie Dentaire)',
                'طب الأسنان المحافظ واللبي (OCE / Endodontie)',
                'تعويضات الأسنان الثابتة والمتحركة (Prothèse Dentaire)',
                'تقويم الأسنان والفكين (ODF)',
                'أمراض اللثة وجراحة الفم (Parodontologie & Chirurgie)',
                'الأنسجة والأجنة والمواد السنية (Biomatériaux & Histologie)',
                'علم الأشعة والتخدير السني (Radiologie Dentaire)',
            ],
        ],
        [
            'domain' => 'العلوم الطبية والبيطرية (Sciences Médicales)',
            'specialty' => 'الطب البيطري والشبه طبي (Vétérinaire & Paramédical)',
            'modules' => [
                'التشريح المقارن والبيطري (Anatomie Comparée)',
                'علم وظائف الأعضاء والبيوكيمياء (Physiologie & Biochimie)',
                'علم الطفيليات والميكروبيولوجيا البيطرية (Parasitologie)',
                'أمراض الحيوانات والجراحة البيطرية (Pathologie & Chirurgie)',
                'أساسيات التمريض والعناية التمريضية (Soins Infirmiers)',
                'علم الأدوية والصحة العمومية (Pharmacologie & Santé Publique)',
            ],
        ],
        [
            'domain' => 'علوم المادة (SM - Sciences de la Matière)',
            'specialty' => 'جذع مشترك وعلوم الفيزياء (SM - Physique)',
            'modules' => [
                'ميكانيك الكم (Mécanique Quantique)',
                'الكهرومغناطيسية والأمواج (Électromagnétisme & Vibrations)',
                'الديناميكا الحرارية والفيزياء الإحصائية (Physique Statistique)',
                'البصريات الهندسية والموجية (Optique Géométrique & Ondulatoire)',
                'الفيزياء النووية والجسيمات (Physique Nucléaire)',
                'فيزياء الحالة الصلبة والمواد (Physique du Solide)',
                'الفيزياء الرياضية والطرق العددية (Physique Mathématique)',
            ],
        ],
        [
            'domain' => 'علوم المادة (SM - Sciences de la Matière)',
            'specialty' => 'الكيمياء الأساسية والتطبيقية (SM - Chimie)',
            'modules' => [
                'الكيمياء العضوية المعمقة (Chimie Organique)',
                'الكيمياء التحليلية والتحليل الطيفي (Spectroscopie & Analyse)',
                'الكيمياء الفيزيائية والحركية (Chimie Physique & Cinétique)',
                'الكيمياء المعدنية واللاعضوية (Chimie Minérale)',
                'الكيمياء الكهربائية (Électrochimie)',
                'كيمياء البوليمرات والمواد (Chimie des Polymères)',
                'الكيمياء الكمية والنمذجة (Chimie Quantique)',
            ],
        ],
        [
            'domain' => 'علوم الطبيعة والحياة والأرض (SNV & STU)',
            'specialty' => 'البيولوجيا والبيوكيمياء والميكروبيولوجيا (SNV)',
            'modules' => [
                'علم الخلية والبيولوجيا الجزيئية (Biologie Cellulaire & Moléculaire)',
                'الكيمياء الحيوية الأيضية والإنزيمات (Biochimie)',
                'علم الوراثة والهندسة الوراثية (Génétique)',
                'الميكروبيولوجيا العامة والطبية (Microbiologie)',
                'علم المناعة (Immunologie)',
                'فيزيولوجيا الحيوان والنبات (Physiologie Animale & Végétale)',
                'الإحصاء الحيوي والبيوإعلامية (Biostatistique & Bioinformatique)',
            ],
        ],
        [
            'domain' => 'علوم الطبيعة والحياة والأرض (SNV & STU)',
            'specialty' => 'العلوم الفلاحية والبيئة والجيولوجيا (Agronomie & STU)',
            'modules' => [
                'علم التربة والخصوبة الفلاحية (Pédologie)',
                'وقاية النباتات والزراعة المستدامة (Agronomie & Phytotechnie)',
                'التغذية وعلوم الأغذية (Sciences Alimentaires)',
                'علم البيئة والتنوع البيولوجي (Écologie Générale)',
                'الجيولوجيا العامة وعلم المعادن (Géologie & Minéralogie)',
                'الهيدروجيولوجيا والجغرافيا الطبيعية (Hydrogéologie)',
                'تهيئة الإقليم ونظم المعلومات الجغرافية (SIG / Aménagement)',
            ],
        ],
        [
            'domain' => 'العلوم الاقتصادية والتجارية والتسيير (SECG)',
            'specialty' => 'المالية والمحاسبة والاقتصاد والتسيير (SECG)',
            'modules' => [
                'المحاسبة المالية المعمقة وفق النظام SCF (Comptabilité SCF)',
                'التحليل المالي وتشخيص المؤسسة (Analyse Financière)',
                'الاقتصاد الجزئي والاقتصاد الكلي (Micro & Macroéconomie)',
                'الرياضيات المالية والإحصاء التطبيقي (Mathématiques Financières)',
                'الاقتصاد القياسي والبحوث العملياتية (Économétrie)',
                'الاقتصاد النقدي والمصرفي (Économie Monétaire & Bancaire)',
                'التسويق وسلوك المستهلك (Marketing)',
                'مراقبة التسيير والمحاسبة التحليلية (Contrôle de Gestion)',
                'إدارة الموارد البشرية والمناجمنت (Management & GRH)',
                'المالية العمومية والجباية (Fiscalité & Finances Publiques)',
            ],
        ],
        [
            'domain' => 'الحقوق والعلوم السياسية (Droit & Sciences Po)',
            'specialty' => 'الحقوق والعلوم السياسية (Droit & Sciences Po)',
            'modules' => [
                'القانون المدني والالتزامات والعقود (Droit Civil)',
                'القانون الدستوري والنظم السياسية (Droit Constitutionnel)',
                'القانون الإداري والمنازعات الإدارية (Droit Administratif)',
                'القانون التجاري والشركات (Droit Commercial)',
                'القانون الجنائي والإجراءات الجزائية (Droit Pénal)',
                'قانون الأسرة والمواريث (Droit de la Famille)',
                'قانون العمل والعلاقات المهنية (Droit du Travail)',
                'قانون الإجراءات المدنية والإدارية (CPCA)',
                'العلاقات الدولية والمنظمات (Relations Internationales)',
            ],
        ],
        [
            'domain' => 'الآداب واللغات الأجنبية والترجمة (Lettres & Langues)',
            'specialty' => 'اللغة العربية واللغات الأجنبية والترجمة',
            'modules' => [
                'اللسانيات العامة والتطبيقية (Linguistique)',
                'النحو والصرف والبلاغة والعروض (Grammaire & Rhétorique)',
                'الأدب المقارن والنقد الأدبي (Littérature Comparée)',
                'الصوتيات وعلم الأصوات (Phonétique & Phonologie)',
                'الترجمة التحريرية والفورية (Traduction & Interprétariat)',
                'منهجية البحث الأكاديمي والتحرير (Méthodologie)',
                'تحليل الخطاب والتداولية (Analyse du Discours)',
                'تعليمية اللغات الأجنبية (Didactique FLE / TEFL)',
            ],
        ],
        [
            'domain' => 'العلوم الإنسانية والاجتماعية والإسلامية (SHS & ENS)',
            'specialty' => 'علم النفس والاجتماع والإعلام والشريعة وSTAPS',
            'modules' => [
                'علم النفس العيادي والتربوي والتنموي (Psychologie)',
                'الأرطوفونيا واضطرابات اللغة (Orthophonie)',
                'علم الاجتماع والمنهجية الاجتماعية (Sociologie)',
                'علوم الإعلام والاتصال والصحافة (Sciences de l\'Information)',
                'الفلسفة المعاصرة والمنطق (Philosophie)',
                'التاريخ الوسيط والمعاصر وعلم الآثار (Histoire)',
                'الفقه والأصول والتفسير والحديث (Sciences Islamiques)',
                'التشريح الرياضي وعلم التدريب (STAPS)',
                'الديداكتيك وعلوم التربية للمدارس العليا (ENS Pédagogie)',
            ],
        ],
    ];

    /**
     * Resolve Wilaya Code or Name across both Arabic and French.
     */
    public static function resolveWilaya(string|int $query): ?array
    {
        if (is_numeric($query) && isset(self::WILAYAS[(int)$query])) {
            return [
                'code' => (int)$query,
                'french' => self::WILAYAS[(int)$query][0],
                'arabic' => self::WILAYAS[(int)$query][1],
            ];
        }

        $cleanQuery = mb_strtolower(trim((string)$query));
        foreach (self::WILAYAS as $code => $names) {
            if (mb_strtolower($names[0]) === $cleanQuery || mb_strtolower($names[1]) === $cleanQuery) {
                return ['code' => $code, 'french' => $names[0], 'arabic' => $names[1]];
            }
        }

        // Fuzzy partial match
        foreach (self::WILAYAS as $code => $names) {
            if (str_contains(mb_strtolower($names[0]), $cleanQuery) || str_contains(mb_strtolower($names[1]), $cleanQuery)) {
                return ['code' => $code, 'french' => $names[0], 'arabic' => $names[1]];
            }
        }

        return null;
    }

    /**
     * Expand search query into bilingual variants for database matching.
     */
    public static function expandSearchVariants(string $term): array
    {
        $termLower = mb_strtolower(trim($term));
        if ($termLower === '') {
            return [];
        }

        $variants = [trim($term)];

        // 1. Check Wilayas
        $wilaya = self::resolveWilaya($termLower);
        if ($wilaya) {
            $variants[] = (string)$wilaya['code'];
            $variants[] = $wilaya['french'];
            $variants[] = $wilaya['arabic'];
        }

        // 2. Check Subjects & University Specialties / Modules Bilingual Synonyms
        foreach (self::SUBJECTS as $synonyms) {
            $matched = false;
            foreach ($synonyms as $synonym) {
                $synLower = mb_strtolower($synonym);
                if (str_contains($synLower, $termLower) || str_contains($termLower, $synLower)) {
                    $matched = true;
                    break;
                }
            }
            if ($matched) {
                $variants = array_merge($variants, $synonyms);
            }
        }

        // 3. Check University Catalog Specialties & Modules
        foreach (self::UNIVERSITY_SPECIALTIES as $entry) {
            $specLower = mb_strtolower($entry['specialty']);
            $domainLower = mb_strtolower($entry['domain']);
            if (str_contains($specLower, $termLower) || str_contains($domainLower, $termLower)) {
                $variants[] = $entry['specialty'];
            }
            foreach ($entry['modules'] as $mod) {
                if (str_contains(mb_strtolower($mod), $termLower) || str_contains($termLower, mb_strtolower($mod))) {
                    $variants[] = $mod;
                }
            }
        }

        return array_values(array_unique(array_filter($variants)));
    }

    /**
     * Return structured Algerian Higher Education taxonomy for API consumers.
     */
    public static function getUniversityCatalog(): array
    {
        return [
            'system' => 'Algerian Higher Education (MESRS - LMD, Ingéniorat, Sciences Médicales & Écoles Supérieures)',
            'cycles' => [
                ['code' => 'L1', 'label' => 'أولى جامعي ليسانس (L1)'],
                ['code' => 'L2', 'label' => 'ثانية جامعي ليسانس (L2)'],
                ['code' => 'L3', 'label' => 'ثالثة جامعي ليسانس (L3)'],
                ['code' => 'M1', 'label' => 'ماستر 1 جامعي (M1)'],
                ['code' => 'M2', 'label' => 'ماستر 2 جامعي وتخرج (M2)'],
                ['code' => 'Ingéniorat / CP', 'label' => 'مهندس دولة والأقسام التحضيرية (Ingéniorat / CP)'],
                ['code' => 'Sciences Médicales', 'label' => 'العلوم الطبية والبيطرية (1ère–7ème année)'],
                ['code' => 'Doctorat / Résidanat', 'label' => 'دكتوراه وما بعد التدرج (Doctorat / Résidanat)'],
            ],
            'specialties' => self::UNIVERSITY_SPECIALTIES,
        ];
    }
}
