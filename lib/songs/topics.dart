import 'catalog.dart';

/// The 24 topics of Songs of Zion, from the old app's index (the church's screenshots).
/// Once Firebase holds the topics they come from the server and are edited in the admin
/// site; this list is the fallback.
///
/// Note: the ranges run to 867, while the bundled book has 866 songs.
const draftTopics = <String, List<SongTopic>>{
  'Songs of Zion': [
    SongTopic(en: 'Psalms', te: 'కీర్తనలు', from: 1, to: 75, icon: 'book'),
    SongTopic(en: 'Worship', te: 'ఆరాధన', from: 76, to: 201, icon: 'worship'),
    SongTopic(en: 'Praise', te: 'స్తుతి', from: 202, to: 229, icon: 'music'),
    SongTopic(en: 'Thanksgiving', te: 'కృతజ్ఞతార్పణ', from: 230, to: 252, icon: 'thanks'),
    SongTopic(en: 'New Year', te: 'క్రొత్త సంవత్సరము', from: 253, to: 264, icon: 'calendar'),
    SongTopic(en: 'Birth of Christ', te: 'క్రీస్తు జన్మము', from: 265, to: 271, icon: 'star'),
    SongTopic(en: 'Suffering & Death', te: 'శ్రమలు - మరణము', from: 272, to: 289, icon: 'cross'),
    SongTopic(en: 'Resurrection', te: 'పునరుత్థానము', from: 290, to: 295, icon: 'sun'),
    SongTopic(en: 'Second Coming', te: 'రెండవ రాకడ', from: 296, to: 327, icon: 'cloud'),
    SongTopic(en: 'Gospel Proclamation', te: 'సువార్త ప్రకటన', from: 328, to: 381, icon: 'campaign'),
    SongTopic(en: 'Gospel Invitation', te: 'సువార్త - ఆహ్వానము', from: 382, to: 419, icon: 'invite'),
    SongTopic(en: 'Gospel Confession', te: 'సువార్త ఒప్పుకోలు', from: 420, to: 436, icon: 'heart'),
    SongTopic(en: 'Church', te: 'సంఘము', from: 437, to: 470),
    SongTopic(en: 'Word of God', te: 'దేవుని వాక్యము', from: 471, to: 485, icon: 'book'),
    SongTopic(en: 'Christian Life', te: 'క్రైస్తవ జీవితము', from: 486, to: 554),
    SongTopic(en: 'Christian Prayer', te: 'క్రైస్తవ ప్రార్థన', from: 555, to: 606),
    SongTopic(en: 'Christian Witness', te: 'క్రైస్తవ సాక్ష్యము', from: 607, to: 625),
    SongTopic(en: 'Christian Service', te: 'క్రైస్తవ సేవ', from: 626, to: 650),
    SongTopic(en: 'Christian Victory', te: 'క్రైస్తవ విజయము', from: 651, to: 670),
    SongTopic(en: 'Christian Hope', te: 'క్రైస్తవ నిరీక్షణ', from: 671, to: 742),
    SongTopic(en: 'Christian Consecration', te: 'క్రైస్తవ ప్రతిష్ఠత', from: 743, to: 771),
    SongTopic(en: 'Youth Songs', te: 'యౌవనస్థుల పాటలు', from: 772, to: 789),
    SongTopic(en: 'Choruses', te: 'పల్లవులు', from: 790, to: 838),
    SongTopic(en: 'Additional Songs', te: 'చేర్చబడిన పాటలు', from: 839, to: 867),
  ],
};
