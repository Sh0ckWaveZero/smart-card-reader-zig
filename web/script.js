const statusBadge = document.getElementById('ws-status');
const statusText = statusBadge.querySelector('.status-text');
const photoImg = document.getElementById('id-photo');
const photoIcon = document.getElementById('photo-icon');
const cidDisplay = document.getElementById('citizenID-display');

const fields = [
    'fullNameTH', 'fullNameEN', 'dateOfBirth', 
    'gender', 'issueDate', 'expireDate', 
    'address', 'cardIssuer'
];

let ws;

function connect() {
    ws = new WebSocket('ws://localhost:8182');

    ws.onopen = () => {
        statusBadge.classList.add('connected');
        statusText.textContent = 'Connected';
        console.log('Connected to Zig Service');
    };

    ws.onclose = () => {
        statusBadge.classList.remove('connected');
        statusText.textContent = 'Disconnected';
        console.log('Disconnected. Retrying in 2 seconds...');
        setTimeout(connect, 2000);
    };

    ws.onmessage = (event) => {
        try {
            const data = JSON.parse(event.data);
            
            if (data.status === 'removed') {
                resetUI();
                return;
            }

            updateUI(data);
        } catch (e) {
            console.error('Failed to parse JSON:', e);
        }
    };
}

function formatValue(val) {
    if (!val) return '-';
    // Replace # with space, then trim and collapse multiple spaces
    return val.replace(/#/g, ' ').replace(/\s+/g, ' ').trim();
}

function formatDate(val) {
    if (!val || val.length !== 8) return val;
    const y = val.substring(0, 4);
    const m = val.substring(4, 6);
    const d = val.substring(6, 8);
    
    const months = [
        'ม.ค.', 'ก.พ.', 'มี.ค.', 'เม.ย.', 'พ.ค.', 'มิ.ย.',
        'ก.ค.', 'ส.ค.', 'ก.ย.', 'ต.ค.', 'พ.ย.', 'ธ.ค.'
    ];
    
    const monthIdx = parseInt(m) - 1;
    const monthName = (monthIdx >= 0 && monthIdx < 12) ? months[monthIdx] : m;
    
    return `${parseInt(d)} ${monthName} ${y}`;
}

function formatGender(val) {
    if (val === '1') return 'ชาย';
    if (val === '2') return 'หญิง';
    return val;
}

function updateUI(data) {
    // Basic Details
    fields.forEach(field => {
        const el = document.getElementById(field);
        if (!el) return;
        
        let rawValue = data[field];
        let formattedValue = formatValue(rawValue);
        
        if (field === 'dateOfBirth' || field === 'issueDate' || field === 'expireDate') {
            formattedValue = formatDate(formattedValue);
        } else if (field === 'gender') {
            formattedValue = formatGender(formattedValue);
        }
        
        el.textContent = formattedValue;
    });

    // Formatting CID: 0-0000-00000-00-0
    if (data.citizenID) {
        const raw = data.citizenID;
        if (raw.length === 13) {
            cidDisplay.textContent = `${raw[0]}-${raw.slice(1, 5)}-${raw.slice(5, 10)}-${raw.slice(10, 12)}-${raw[12]}`;
        } else {
            cidDisplay.textContent = raw;
        }
    }

    // Photo
    if (data.photo) {
        photoImg.src = `data:image/jpeg;base64,${data.photo}`;
        photoImg.classList.remove('hidden');
        photoIcon.style.display = 'none'; // Hide icon completely
    }
}

function resetUI() {
    fields.forEach(field => {
        const el = document.getElementById(field);
        if (el) el.textContent = '-';
    });
    cidDisplay.textContent = '0-0000-00000-00-0';
    photoImg.src = '';
    photoImg.classList.add('hidden');
    photoIcon.classList.remove('hidden');
}

// Initial connection
connect();
