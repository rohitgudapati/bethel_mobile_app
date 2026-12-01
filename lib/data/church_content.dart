import 'models.dart';

/// Content from bethelprayerhouse.org, used by the demo build.
/// The Firebase backend seeds the same content (backend/seed/content.json).

/// The real weekly schedule (from the church, Nov 2026). All Night Prayer (first Friday of
/// every month, 10:00 PM) is an event, not a weekly service: see the demo events.
const churchServices = <ChurchService>[
  ChurchService(
    id: 1,
    name: 'Sunday Worship Service',
    schedule: 'Every Sunday · 3:00 PM',
    description: 'A powerful worship experience that blends traditional Indian Christian heritage with contemporary '
        'praise: anointed preaching, heartfelt worship and warm fellowship, ending with a shared meal together. '
        'Sunday School for children runs at the same time.',
    image: 'assets/church/worship.jpg',
    icon: IconDataRef.worship,
  ),
  ChurchService(
    id: 6,
    name: 'Bible Study',
    schedule: 'Every Wednesday · 7:30 PM',
    description: 'An hour in the Word together, online. Join on Zoom from anywhere: bring your Bible and your questions.',
    image: 'assets/church/sanctuary.jpg',
    icon: IconDataRef.bible,
    joinUrl: 'https://zoom.us/join',
  ),
  ChurchService(
    id: 7,
    name: 'Sister’s Meeting',
    schedule: 'Every Wednesday · 12:00 PM',
    description: 'Sisters gather for prayer, worship and the Word, with time to share and encourage one another.',
    image: 'assets/picture1.png',
  ),
  ChurchService(
    id: 2,
    name: 'Church Prayer Meeting',
    schedule: 'Every Friday · 7:30 PM',
    description: 'Dedicated time for corporate prayer and intercession for church and community needs, '
        'building spiritual strength together.',
    image: 'assets/pray.png',
  ),
];

const churchMinistries = <Ministry>[
  Ministry(
    id: 1,
    name: 'Children\'s Ministry',
    info: 'Age-appropriate Sunday School that runs alongside the Sunday worship service.',
    image: 'assets/ministriesimage.png',
    meets: 'Sundays · 3:00 PM',
  ),
  Ministry(
    id: 2,
    name: 'Youth Ministry',
    info: 'Practical teaching, small group discussions and mentorship, and annual youth retreats and conferences.',
    image: 'assets/picture2.png',
    meets: 'Sundays · 6:30 PM',
  ),
  Ministry(
    id: 3,
    name: 'Sister\'s Ministry',
    info: 'Prayer gatherings and worship, mentoring and discipleship programs, and monthly fellowship events.',
    image: 'assets/picture1.png',
    meets: 'Every other Sunday',
  ),
  Ministry(
    id: 4,
    name: 'Prayer Ministry',
    info: 'Corporate prayer every Friday at 7:30 PM, and all night prayer from 10:00 PM on the first Friday of each month.',
    image: 'assets/pray.png',
    meets: 'Fridays · 7:30 PM',
  ),
  Ministry(
    id: 5,
    name: 'Indian International Student Ministry',
    info: 'A family away from home for Indian international students across the Chicago area, including UIC, IIT, '
        'Lewis University, DePaul, NIU and North Central College. Fellowship and Indian festivals, academic and career '
        'guidance, airport pickups, help with housing and transportation, home-cooked Indian meals, and worship in a '
        'culturally familiar setting.',
    image: 'assets/master4.png',
    meets: 'Join us on Sundays',
  ),
];

const churchElders = <Elder>[
  Elder(
    id: 1,
    name: 'Bro. Moses Polugari',
    role: 'Elder',
    bio:
        'Bro. Moses leads with a deep commitment to the apostles\' teaching. His servant heart ensures that God\'s Word '
        'is faithfully proclaimed, guiding our church in sound doctrine and spiritual truth with passion and dedication.',
    image: 'assets/church/elder_moses.jpg',
    phone: '(818) 610-9650',
  ),
  Elder(
    id: 2,
    name: 'Bro. Vinod Somepalli',
    role: 'Elder',
    bio: 'Bro. Vinod exemplifies compassionate care, dedicating himself to nurturing the church family. He shepherds '
        'with a thoughtful and prayerful approach, ensuring every member feels supported and cherished in their walk '
        'with Christ.',
    image: 'assets/church/elder_vinod.jpg',
    phone: '(630) 854-7335',
  ),
];

const eldersIntro = 'Bethel Prayer House is lovingly guided by elders who serve with wisdom and humility. These '
    'dedicated leaders are called to shepherd the congregation, embodying servant leadership as they teach God\'s Word '
    'and provide spiritual care for our church family.';
