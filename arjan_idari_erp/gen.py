import hashlib
import os
import firebase_admin
from firebase_admin import credentials, firestore

# Package name for Attadbir (Admin ERP) app
PACKAGE_NAME = "com.arjan.admin_erp"
SECRET_KEY = "ARJAN_SECRET_KEY"

# Initialize Firebase Admin SDK
if not firebase_admin._apps:
    cred = credentials.Certificate("serviceAccountKey.json")
    firebase_admin.initialize_app(cred)

db = firestore.client()

def generate_activation_code(school_code, admin_name, admin_phone, device_id):
    """
    Generate activation code using:
    Package Name + School Code + Admin Phone + Admin Name + Device ID
    """
    clean_school = school_code.strip().upper()
    clean_name = admin_name.strip().lower()
    clean_phone = admin_phone.strip().replace(" ", "")
    clean_device = device_id.strip().upper()

    base_string = f"{PACKAGE_NAME}-{clean_school}-{clean_phone}-{clean_name}-{clean_device}-{SECRET_KEY}"
    bytes_data = base_string.encode('utf-8')
    digest = hashlib.md5(bytes_data).hexdigest().upper()
    
    return f"ARJAN-{digest[:4]}-{digest[4:8]}"

def save_to_firebase(school_code, activation_code, admin_name, admin_phone, device_id):
    try:
        doc_ref = db.collection('attadbir').document(school_code.strip().upper())
        
        # Check if school already exists
        doc = doc_ref.get()
        
        if doc.exists:
            # If school exists, add new device to allowed devices list
            doc_ref.update({
                'allowedDevices': firestore.ArrayUnion([device_id.strip().upper()]),
                'updatedAt': firestore.SERVER_TIMESTAMP
            })
            print("\n[i] Added new allowed device to existing school.")
        else:
            # If first registration, assign device as Master Owner
            doc_ref.set({
                'activationCode': activation_code,
                'schoolCode': school_code.strip().upper(),
                'adminName': admin_name.strip(),
                'adminPhone': admin_phone.strip(),
                'boundPackage': PACKAGE_NAME,
                'ownerDeviceId': device_id.strip().upper(),  # First device with primary authority
                'allowedDevices': [device_id.strip().upper()], # Approved devices list
                'pendingDevices': [],                         # Devices pending approval
                'isActive': True,
                'expiryDate': '2027-08-31',
                'createdAt': firestore.SERVER_TIMESTAMP,
                'updatedAt': firestore.SERVER_TIMESTAMP
            })
            print("\n[i] School created and device assigned as (Master Owner).")
            
        return True
    except Exception as e:
        print(f"\n[!] Firebase Error: {e}")
        return False

def main():
    os.system('cls' if os.name == 'nt' else 'clear')
    print("==================================================")
    print("  ATTADBIR APP (ADMIN) - MULTI-DEVICE GENERATOR   ")
    print("==================================================")
    print()
    
    school_code = input("1. Enter School Code (e.g. RHD): ").strip().upper()
    admin_name  = input("2. Enter Admin/User Name: ").strip()
    admin_phone = input("3. Enter Admin Phone Number: ").strip()
    device_id   = input("4. Enter Device ID: ").strip()
    
    if not school_code or not admin_name or not admin_phone or not device_id:
        print("\n[!] Error: All fields are required to generate activation code!")
    else:
        code = generate_activation_code(school_code, admin_name, admin_phone, device_id)
        print("\n[⏳] Connecting to Firebase and updating data...")
        
        success = save_to_firebase(school_code, code, admin_name, admin_phone, device_id)
        
        if success:
            print("\n" + "="*50)
            print(f" SUCCESS! Data saved & activation code generated: {code}")
            print(f" Bound to app: {PACKAGE_NAME}")
            print("="*50)
        else:
            print("\n[!] Failed to connect to Firebase database!")
    
    print("\nPress Enter to exit...")
    input()

if __name__ == "__main__":
    main()