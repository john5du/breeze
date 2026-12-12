import AppIntents

/// App Shortcuts 在构建时提取时长和同义词，rawValue 为设备定时分钟数。
enum ACOffTimerDelay: Int, AppEnum {
    case minutes30 = 30
    case minutes60 = 60
    case minutes90 = 90
    case minutes120 = 120
    case minutes150 = 150
    case minutes180 = 180
    case minutes210 = 210
    case minutes240 = 240
    case minutes270 = 270
    case minutes300 = 300
    case minutes330 = 330
    case minutes360 = 360
    case minutes390 = 390
    case minutes420 = 420
    case minutes450 = 450
    case minutes480 = 480
    case minutes510 = 510
    case minutes540 = 540
    case minutes570 = 570
    case minutes600 = 600
    case minutes630 = 630
    case minutes660 = 660
    case minutes690 = 690
    case minutes720 = 720
    case minutes750 = 750
    case minutes780 = 780
    case minutes810 = 810
    case minutes840 = 840
    case minutes870 = 870
    case minutes900 = 900
    case minutes930 = 930
    case minutes960 = 960
    case minutes990 = 990
    case minutes1020 = 1020
    case minutes1050 = 1050
    case minutes1080 = 1080
    case minutes1110 = 1110
    case minutes1140 = 1140
    case minutes1170 = 1170
    case minutes1200 = 1200
    case minutes1230 = 1230
    case minutes1260 = 1260
    case minutes1290 = 1290
    case minutes1320 = 1320
    case minutes1350 = 1350
    case minutes1380 = 1380
    case minutes1410 = 1410

    static let typeDisplayRepresentation = TypeDisplayRepresentation(name: "延时时长")
    static let caseDisplayRepresentations: [ACOffTimerDelay: DisplayRepresentation] = [
        .minutes30: .init(title: "30分钟", synonyms: ["半小时"]),
        .minutes60: .init(title: "1小时", synonyms: ["1个小时", "60分钟"]),
        .minutes90: .init(title: "1小时30分钟", synonyms: ["1个半小时", "1小时半", "1.5小时", "90分钟"]),
        .minutes120: .init(title: "2小时", synonyms: ["2个小时", "120分钟"]),
        .minutes150: .init(title: "2小时30分钟", synonyms: ["2个半小时", "2小时半", "2.5小时"]),
        .minutes180: .init(title: "3小时", synonyms: ["3个小时"]),
        .minutes210: .init(title: "3小时30分钟", synonyms: ["3个半小时", "3小时半", "3.5小时"]),
        .minutes240: .init(title: "4小时", synonyms: ["4个小时"]),
        .minutes270: .init(title: "4小时30分钟", synonyms: ["4个半小时", "4小时半", "4.5小时"]),
        .minutes300: .init(title: "5小时", synonyms: ["5个小时"]),
        .minutes330: .init(title: "5小时30分钟", synonyms: ["5个半小时", "5小时半", "5.5小时"]),
        .minutes360: .init(title: "6小时", synonyms: ["6个小时"]),
        .minutes390: .init(title: "6小时30分钟", synonyms: ["6个半小时", "6小时半", "6.5小时"]),
        .minutes420: .init(title: "7小时", synonyms: ["7个小时"]),
        .minutes450: .init(title: "7小时30分钟", synonyms: ["7个半小时", "7小时半", "7.5小时"]),
        .minutes480: .init(title: "8小时", synonyms: ["8个小时"]),
        .minutes510: .init(title: "8小时30分钟", synonyms: ["8个半小时", "8小时半", "8.5小时"]),
        .minutes540: .init(title: "9小时", synonyms: ["9个小时"]),
        .minutes570: .init(title: "9小时30分钟", synonyms: ["9个半小时", "9小时半", "9.5小时"]),
        .minutes600: .init(title: "10小时", synonyms: ["10个小时"]),
        .minutes630: .init(title: "10小时30分钟", synonyms: ["10个半小时", "10小时半", "10.5小时"]),
        .minutes660: .init(title: "11小时", synonyms: ["11个小时"]),
        .minutes690: .init(title: "11小时30分钟", synonyms: ["11个半小时", "11小时半", "11.5小时"]),
        .minutes720: .init(title: "12小时", synonyms: ["12个小时"]),
        .minutes750: .init(title: "12小时30分钟", synonyms: ["12个半小时", "12小时半", "12.5小时"]),
        .minutes780: .init(title: "13小时", synonyms: ["13个小时"]),
        .minutes810: .init(title: "13小时30分钟", synonyms: ["13个半小时", "13小时半", "13.5小时"]),
        .minutes840: .init(title: "14小时", synonyms: ["14个小时"]),
        .minutes870: .init(title: "14小时30分钟", synonyms: ["14个半小时", "14小时半", "14.5小时"]),
        .minutes900: .init(title: "15小时", synonyms: ["15个小时"]),
        .minutes930: .init(title: "15小时30分钟", synonyms: ["15个半小时", "15小时半", "15.5小时"]),
        .minutes960: .init(title: "16小时", synonyms: ["16个小时"]),
        .minutes990: .init(title: "16小时30分钟", synonyms: ["16个半小时", "16小时半", "16.5小时"]),
        .minutes1020: .init(title: "17小时", synonyms: ["17个小时"]),
        .minutes1050: .init(title: "17小时30分钟", synonyms: ["17个半小时", "17小时半", "17.5小时"]),
        .minutes1080: .init(title: "18小时", synonyms: ["18个小时"]),
        .minutes1110: .init(title: "18小时30分钟", synonyms: ["18个半小时", "18小时半", "18.5小时"]),
        .minutes1140: .init(title: "19小时", synonyms: ["19个小时"]),
        .minutes1170: .init(title: "19小时30分钟", synonyms: ["19个半小时", "19小时半", "19.5小时"]),
        .minutes1200: .init(title: "20小时", synonyms: ["20个小时"]),
        .minutes1230: .init(title: "20小时30分钟", synonyms: ["20个半小时", "20小时半", "20.5小时"]),
        .minutes1260: .init(title: "21小时", synonyms: ["21个小时"]),
        .minutes1290: .init(title: "21小时30分钟", synonyms: ["21个半小时", "21小时半", "21.5小时"]),
        .minutes1320: .init(title: "22小时", synonyms: ["22个小时"]),
        .minutes1350: .init(title: "22小时30分钟", synonyms: ["22个半小时", "22小时半", "22.5小时"]),
        .minutes1380: .init(title: "23小时", synonyms: ["23个小时"]),
        .minutes1410: .init(title: "23小时30分钟", synonyms: ["23个半小时", "23小时半", "23.5小时"]),
    ]
}
